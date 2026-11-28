# Esper - Complex Event Processing, Streaming SQL and Event Series Analysis for Java

Esper is a component for complex event processing (CEP), streaming SQL and event series analysis, available for Java as Esper, and for .NET as NEsper.

Esper's home page and documentation are at http://www.espertech.com/esper

Esper and NEsper are open-source software available under the GNU General Public License (GPL) version 2 (GPL v2).

This repository tracks changes since release 5.2.0 and as of April 6, 2015. The repository prior to that date was the Codehaus repository which has been discontinued.

Esper and NEsper including documentation are copyrighted and the copyright is owned by EsperTech Inc., unauthorized reproduction or distribution of this copyrighted work is illegal.

For commercial licensing terms, please contact EsperTech Inc. for any inquiry.

# Note on Master versus Releases

At this time Master tracks version 6.0 and up development. Since version 9.0.0 Esper requires Java 17 (older versions required Java 8).

# Local Windows build

On the machine configured with the local Esper test services, run from PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\build-local.ps1
```

Alternatively, run `build-local.cmd` from the Windows command prompt.

The script starts the configured loopback-only MySQL, RabbitMQ, and Kafka instances, runs `mvn clean install`, then stops the instances it started. Add `-CheckServices` to check service startup and shutdown without running Maven. Ports 3306, 5672, 9092, and 9093 must be free. It requires the previously installed JDK, Maven, GPG signing key, test database, and broker configurations; service logs are written to a temporary directory printed at startup. The test database credentials are for local testing only. Protect the GPG signing key before using it for releases.
