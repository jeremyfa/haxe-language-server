package hxls;

import hxls.core.workspace.Uri;
import utest.Assert;

class UriTest extends utest.Test {

    function testUnixPaths() {
        Assert.equals('/home/me/My Project/src/Main.hx', Uri.toPath('file:///home/me/My%20Project/src/Main.hx'));
        Assert.equals('file:///home/me/My%20Project/src/Main.hx', Uri.fromPath('/home/me/My Project/src/Main.hx'));
        Assert.equals('/tmp/é+a', Uri.toPath(Uri.fromPath('/tmp/é+a')));
    }

    function testWindowsPaths() {
        Assert.equals('c:\\Users\\me\\Main.hx', Uri.toPath('file:///c%3A/Users/me/Main.hx'));
        Assert.equals('c:\\Users\\me\\Main.hx', Uri.toPath('file:///C:/Users/me/Main.hx'));
        Assert.equals('file:///c%3A/Users/me/Main.hx', Uri.fromPath('C:\\Users\\me\\Main.hx'));
        Assert.equals('file:///c%3A/Users/me/Main.hx', Uri.fromPath('c:/Users/me/Main.hx'));
        Assert.equals('file://server/share/a.hx', Uri.fromPath('\\\\server\\share\\a.hx'));
        Assert.equals('\\\\server\\share\\a.hx', Uri.toPath('file://server/share/a.hx'));
    }

    function testTheSameFileWrittenTwoWays() {
        Assert.equals(Uri.normalize('file:///C:/a/B.hx'), Uri.normalize('file:///c%3A/a/B.hx'));
        Assert.equals('untitled:Untitled-1', Uri.normalize('untitled:Untitled-1'));
        Assert.isNull(Uri.toPath('untitled:Untitled-1'));
        Assert.isTrue(Uri.hasExtension('file:///a/B.HX', 'hx'));
    }

}
