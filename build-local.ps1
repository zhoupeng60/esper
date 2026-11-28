param([switch] $CheckServices)

$ErrorActionPreference = 'Stop'

$javaHome = [Environment]::GetEnvironmentVariable('JAVA_HOME', 'User')
if (-not $javaHome) {
    $javaHome = $env:JAVA_HOME
}
$mavenHome = [Environment]::GetEnvironmentVariable('MAVEN_HOME', 'User')
if (-not $mavenHome) {
    $mavenHome = $env:MAVEN_HOME
}
if (-not $javaHome -or -not $mavenHome) {
    throw 'JAVA_HOME and MAVEN_HOME must point to the installed JDK and Maven.'
}
$tools = Join-Path $env:LOCALAPPDATA 'Programs\EsperTestTools'
$mysqlBase = 'C:\Program Files\MySQL\MySQL Server 8.4'
$mysqlData = Join-Path $env:LOCALAPPDATA 'EsperTestMySQL'
$rabbitBase = Join-Path $tools 'rabbitmq_server-4.4.1'
$rabbitData = Join-Path $env:LOCALAPPDATA 'EsperTestRabbitMQ'
$kafkaBase = Join-Path $tools 'kafka_2.13-4.4.0'
$java = Join-Path $javaHome 'bin\java.exe'
$maven = Join-Path $mavenHome 'bin\mvn.cmd'
$mysql = Join-Path $mysqlBase 'bin\mysqld.exe'
$mysqlClient = Join-Path $mysqlBase 'bin\mysql.exe'
$mysqlAdmin = Join-Path $mysqlBase 'bin\mysqladmin.exe'
$rabbitServer = Join-Path $rabbitBase 'sbin\rabbitmq-server.bat'
$rabbitControl = Join-Path $rabbitBase 'sbin\rabbitmqctl.bat'
$kafkaConfig = Join-Path $kafkaBase 'config\esper-test.properties'

function Test-LocalPort([int] $Port) {
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $client.Connect('127.0.0.1', $Port)
        return $true
    } catch [System.Net.Sockets.SocketException] {
        return $false
    } finally {
        $client.Dispose()
    }
}

function Wait-ForService($Process, [string] $Name, [int] $Port) {
    $deadline = [DateTime]::UtcNow.AddSeconds(90)
    while ([DateTime]::UtcNow -lt $deadline) {
        $Process.Refresh()
        if ($Process.HasExited) {
            throw "$Name exited during startup. See the logs in $logDir."
        }
        if (Test-LocalPort $Port) {
            return
        }
        Start-Sleep -Seconds 1
    }
    throw "$Name did not start on port $Port. See the logs in $logDir."
}

foreach ($path in @($java, $maven, $mysql, $mysqlClient, $mysqlAdmin, $mysqlData, $rabbitServer, $rabbitControl,
        (Join-Path $rabbitData 'esper-test.conf'), (Join-Path $kafkaBase 'libs'),
        $kafkaConfig, 'C:\Program Files\Erlang OTP\bin\erl.exe')) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Required local test setup not found: $path"
    }
}
foreach ($port in @(3306, 5672, 9092, 9093)) {
    if (Test-LocalPort $port) {
        throw "Port $port is already in use. Stop the existing service before running this script."
    }
}

$env:JAVA_HOME = $javaHome
$env:Path = "$javaHome\bin;$mavenHome\bin;$([Environment]::GetEnvironmentVariable('Path', 'Machine'));$([Environment]::GetEnvironmentVariable('Path', 'User'));$env:Path"
if (-not (Get-Command 'gpg.exe' -ErrorAction SilentlyContinue)) {
    throw 'GPG was not found on PATH; Maven requires it to sign artifacts.'
}
$env:ERLANG_HOME = 'C:\Program Files\Erlang OTP'
$env:RABBITMQ_BASE = $rabbitData
$env:RABBITMQ_CONFIG_FILE = Join-Path $rabbitData 'esper-test'
$env:RABBITMQ_NODENAME = 'espertest@localhost'
$env:RABBITMQ_NODE_IP_ADDRESS = '127.0.0.1'
$env:ERL_EPMD_ADDRESS = '127.0.0.1'
$env:RABBITMQ_SERVER_ADDITIONAL_ERL_ARGS = '-kernel inet_dist_use_interface {127,0,0,1}'
$logDir = Join-Path $env:TEMP ("esper-build-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $logDir | Out-Null
$mysqlProcess = $null
$rabbitProcess = $null
$kafkaProcess = $null
$buildExit = 1

try {
    Write-Host "Service logs: $logDir"
    $mysqlArgs = @('--no-defaults', "--basedir=`"$mysqlBase`"", "--datadir=`"$mysqlData`"",
        '--bind-address=127.0.0.1', '--port=3306', '--mysqlx=0', '--console')
    $mysqlProcess = Start-Process -FilePath $mysql -ArgumentList $mysqlArgs -PassThru -NoNewWindow `
        -RedirectStandardOutput (Join-Path $logDir 'mysql.out.log') -RedirectStandardError (Join-Path $logDir 'mysql.err.log')
    Wait-ForService $mysqlProcess 'MySQL' 3306

    # Warm the MySQL authentication cache over TLS for the repository's local test account.
    $dbSupport = Get-Content -Raw (Join-Path $PSScriptRoot 'common\src\main\java\com\espertech\esper\common\internal\epl\historical\database\connection\SupportDatabaseURL.java')
    $userMatch = [regex]::Match($dbSupport, 'DBUSER\s*=\s*"([^"]+)"')
    $passwordMatch = [regex]::Match($dbSupport, 'DBPWD\s*=\s*"([^"]+)"')
    if (-not $userMatch.Success -or -not $passwordMatch.Success) {
        throw 'Could not read the configured local database test credentials.'
    }
    $previousMysqlPassword = $env:MYSQL_PWD
    try {
        $env:MYSQL_PWD = $passwordMatch.Groups[1].Value
        & $mysqlClient --no-defaults --host=127.0.0.1 --port=3306 --ssl-mode=REQUIRED "--user=$($userMatch.Groups[1].Value)" --execute='SELECT 1' | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw 'Could not authenticate to the local test database over TLS.'
        }
    } finally {
        $env:MYSQL_PWD = $previousMysqlPassword
    }

    $rabbitProcess = Start-Process -FilePath $env:ComSpec -ArgumentList "/c `"`"$rabbitServer`"`"" -PassThru -NoNewWindow `
        -RedirectStandardOutput (Join-Path $logDir 'rabbitmq.out.log') -RedirectStandardError (Join-Path $logDir 'rabbitmq.err.log')
    Wait-ForService $rabbitProcess 'RabbitMQ' 5672

    $kafkaArgs = @('-cp', "`"$kafkaBase\libs\*`"", 'kafka.Kafka', "`"$kafkaConfig`"")
    $kafkaProcess = Start-Process -FilePath $java -ArgumentList $kafkaArgs -PassThru -NoNewWindow `
        -RedirectStandardOutput (Join-Path $logDir 'kafka.out.log') -RedirectStandardError (Join-Path $logDir 'kafka.err.log')
    Wait-ForService $kafkaProcess 'Kafka' 9092

    if ($CheckServices) {
        Write-Host 'All test services started successfully.'
        $buildExit = 0
    } else {
        Push-Location $PSScriptRoot
        try {
            & $maven clean install
            $buildExit = $LASTEXITCODE
        } finally {
            Pop-Location
        }
    }
} finally {
    if ($rabbitProcess) {
        try {
            $rabbitProcess.Refresh()
            if (-not $rabbitProcess.HasExited) {
                Write-Host 'Stopping RabbitMQ...'
                $control = Start-Process -FilePath $env:ComSpec -ArgumentList "/c `"`"$rabbitControl`" stop`"" -PassThru -NoNewWindow `
                    -RedirectStandardOutput (Join-Path $logDir 'rabbitmq-stop.out.log') -RedirectStandardError (Join-Path $logDir 'rabbitmq-stop.err.log')
                $control.Handle | Out-Null
                if (-not $control.WaitForExit(30000)) {
                    Stop-Process -Id $control.Id
                    throw 'RabbitMQ shutdown timed out.'
                }
                if ($control.ExitCode -ne 0) {
                    throw "RabbitMQ shutdown failed with exit code $($control.ExitCode)."
                }
            }
            if ($mysqlProcess -and $userMatch -and $userMatch.Success -and $passwordMatch -and $passwordMatch.Success) {
                try {
                    $mysqlProcess.Refresh()
                    if (-not $mysqlProcess.HasExited) {
                        Write-Host 'Stopping MySQL...'
                        $previousMysqlPassword = $env:MYSQL_PWD
                        try {
                            $env:MYSQL_PWD = $passwordMatch.Groups[1].Value
                            & $mysqlAdmin --no-defaults --host=127.0.0.1 --port=3306 --ssl-mode=REQUIRED "--user=$($userMatch.Groups[1].Value)" shutdown
                            if ($LASTEXITCODE -ne 0) {
                                throw 'MySQL shutdown failed.'
                            }
                        } finally {
                            $env:MYSQL_PWD = $previousMysqlPassword
                        }
                    }
                } catch {
                    Write-Warning "$_ Check the service logs in $logDir."
                    $buildExit = 1
                }
            }
            if ($mysqlProcess) {
                $children = Get-CimInstance Win32_Process -Filter "ParentProcessId = $($mysqlProcess.Id)"
                foreach ($child in $children) {
                    if ($child.Name -eq 'mysqld.exe') {
                        Stop-Process -Id $child.ProcessId -ErrorAction SilentlyContinue
                    }
                }
            }
        } catch {
            Write-Warning "$_ Check the service logs in $logDir."
            $buildExit = 1
        }
    }
    foreach ($process in @($kafkaProcess, $mysqlProcess, $rabbitProcess)) {
        if ($process) {
            try {
                $process.Refresh()
                if (-not $process.HasExited) {
                    Write-Host "Stopping process $($process.Id)..."
                    Stop-Process -Id $process.Id
                    $process.WaitForExit()
                }
            } catch {
                Write-Warning "Could not stop process $($process.Id): $_"
                $buildExit = 1
            }
        }
    }
}
exit $buildExit
