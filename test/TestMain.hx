import utest.Runner;
import utest.ui.Report;

class TestMain {

    static function main():Void {
        final runner = new Runner();
        final only = Sys.getEnv('HXLS_TEST_ONLY');
        if (only != null && only != '') runner.globalPattern = new EReg(only, '');
        runner.addCase(new hxls.LoopTest());
        runner.addCase(new hxls.ProtocolTest());
        runner.addCase(new hxls.LspFramingTest());
        runner.addCase(new hxls.ServerTest());
        runner.addCase(new hxls.DocumentTest());
        runner.addCase(new hxls.MoveFilesTest());
        runner.addCase(new hxls.TextRefactorsTest());
        runner.addCase(new hxls.UriTest());
        runner.addCase(new hxls.CompilerFramingTest());
        runner.addCase(new hxls.e2e.DiagnosticsTest());
        runner.addCase(new hxls.e2e.ProjectReadTest());
        runner.addCase(new hxls.e2e.GlobalCheckTest());
        runner.addCase(new hxls.e2e.OutputTest());
        runner.addCase(new hxls.e2e.MoveFilesE2ETest());
        runner.addCase(new hxls.e2e.RefactorsE2ETest());
        runner.addCase(new hxls.e2e.CompilerMethodsTest());
        runner.addCase(new hxls.e2e.InteractionTest());
        runner.addCase(new hxls.e2e.NavigationTest());
        runner.addCase(new hxls.e2e.SyntaxTest());
        runner.addCase(new hxls.e2e.CodeActionsTest());
        runner.addCase(new hxls.e2e.HxmlTest());
        runner.addCase(new hxls.e2e.ExcludeTest());
        runner.addCase(new hxls.e2e.HostsTest());
        Report.create(runner);
        runner.run();
    }

}
