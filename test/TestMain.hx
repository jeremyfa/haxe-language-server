import utest.Runner;
import utest.ui.Report;

class TestMain {

    static function main():Void {
        final runner = new Runner();
        runner.addCase(new hxls.LoopTest());
        runner.addCase(new hxls.ProtocolTest());
        runner.addCase(new hxls.LspFramingTest());
        runner.addCase(new hxls.ServerTest());
        Report.create(runner);
        runner.run();
    }

}
