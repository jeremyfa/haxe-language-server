import haxe.display.FsPath;
import haxe.ds.ReadOnlyArray;
import languageServerProtocol.protocol.Protocol;
import hxls.core.workspace.Document;
import hxls.core.workspace.Document.DocumentOffsetKind;

using StringTools;
using hxls.core.display.DotPath;
using hxls.core.display.Extensions;
using hxls.core.extensions.ArrayExtensions;
using hxls.core.extensions.DocumentUriExtensions;
using hxls.core.extensions.FsPathExtensions;
using hxls.core.extensions.FunctionFormattingConfigExtensions;
using hxls.core.extensions.PositionExtensions;
using hxls.core.extensions.RangeExtensions;
using hxls.core.extensions.ResponseErrorExtensions;
using hxls.core.extensions.StringExtensions;
using hxls.core.util.Nulls;
