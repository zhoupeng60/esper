/*
 ***************************************************************************************
 *  Copyright (C) 2006 EsperTech, Inc. All rights reserved.                            *
 *  http://www.espertech.com/esper                                                     *
 *  http://www.espertech.com                                                           *
 *  ---------------------------------------------------------------------------------- *
 *  The software in this package is published under the terms of the GPL license       *
 *  a copy of which has been included with this distribution in the license.txt file.  *
 ***************************************************************************************
 */
package com.espertech.esper.common.internal.context.util;

import com.espertech.esper.common.client.util.StatementType;
import com.espertech.esper.common.internal.type.AnnotationNoLock;
import junit.framework.TestCase;

import java.lang.annotation.Annotation;

public class TestStatementAgentInstanceLockFactory extends TestCase {
    public void testStatelessPartitionLocking() {
        StatementAgentInstanceLockFactoryImpl factory = new StatementAgentInstanceLockFactoryImpl(false, false, false);
        Annotation[] annotations = new Annotation[0];
        assertTrue(factory.getStatementLock("test", -1, annotations, true, StatementType.SELECT) instanceof StatementAgentInstanceLockNoLockImpl);
        assertTrue(factory.getStatementLock("test", 0, annotations, true, StatementType.SELECT) instanceof StatementAgentInstanceLockRW);
        assertTrue(factory.getStatementLock("test", 0, annotations, false, StatementType.SELECT) instanceof StatementAgentInstanceLockRW);
    }

    public void testExplicitLockDisable() {
        Annotation[] noLock = new Annotation[]{new AnnotationNoLock()};
        StatementAgentInstanceLockFactoryImpl factory = new StatementAgentInstanceLockFactoryImpl(false, false, false);
        assertTrue(factory.getStatementLock("test", 0, noLock, true, StatementType.SELECT) instanceof StatementAgentInstanceLockNoLockImpl);
        StatementAgentInstanceLockFactoryImpl disabled = new StatementAgentInstanceLockFactoryImpl(false, true, false);
        assertTrue(disabled.getStatementLock("test", 0, new Annotation[0], true, StatementType.SELECT) instanceof StatementAgentInstanceLockNoLockImpl);
    }
}
