// LimeChat is copyrighted free software by Satoshi Nakagawa <psychs AT limechat DOT net>.
// You can redistribute it and/or modify it under the terms of the GPL version 2 (see the file GPL.txt).

// Regression tests for DCC receive path traversal: file names offered by a remote
// peer must always reduce to one safe path component inside the download folder.

#import <Foundation/Foundation.h>
#import "NSStringHelper.h"


static int failures = 0;

#define Check(cond, ...) do { \
    if (!(cond)) { \
        ++failures; \
        NSLog(@"FAIL (line %d): %@", __LINE__, [NSString stringWithFormat:__VA_ARGS__]); \
    } \
} while (0)

static NSString* U(unichar c)
{
    return [NSString stringWithCharacters:&c length:1];
}

static NSString* Sanitize(NSString* s)
{
    return [s lcf_sanitizedDownloadFileName];
}

static void ExpectName(NSString* input, NSString* expected)
{
    NSString* actual = Sanitize(input);
    Check([actual isEqualToString:expected], @"%@ -> %@ (expected %@)", input, actual, expected);
}

// The properties that must hold for every possible input.
static void CheckInvariants(NSString* input)
{
    NSString* out = Sanitize(input);
    NSString* dir = @"/tmp/lc-dcc-downloads";

    Check(out != nil && out.length > 0, @"empty result for %@", input);
    Check([out rangeOfString:@"/"].location == NSNotFound, @"slash in %@ (from %@)", out, input);
    Check([out rangeOfString:@"\\"].location == NSNotFound, @"backslash in %@ (from %@)", out, input);
    Check([out rangeOfString:@":"].location == NSNotFound, @"colon in %@ (from %@)", out, input);
    Check(![out isEqualToString:@"."] && ![out isEqualToString:@".."], @"dot name from %@", input);
    Check(![out hasPrefix:@"."], @"hidden name %@ (from %@)", out, input);
    Check([out lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 200, @"too long (from %@)", input);
    Check([out dataUsingEncoding:NSUTF8StringEncoding] != nil, @"not valid UTF-8 (from %@)", input);

    for (NSUInteger i = 0; i < out.length; ++i) {
        unichar c = [out characterAtIndex:i];
        Check(c >= 0x20 && c != 0x7F && !(c >= 0x80 && c <= 0x9F), @"control char %04x in %@", c, out);
        Check(!(c >= 0x202A && c <= 0x202E) && !(c >= 0x2066 && c <= 0x2069), @"bidi char in %@", out);
    }

    // Every name is also valid with the in-progress prefix and a collision suffix.
    NSString* withPrefix = [@"__download__" stringByAppendingString:out];
    NSString* full = [dir stringByAppendingPathComponent:withPrefix];
    Check([full lcf_isDirectChildOfDirectory:dir], @"escapes directory: %@ (from %@)", full, input);

    Check([Sanitize(out) isEqualToString:out], @"not idempotent: %@ -> %@", out, Sanitize(out));
}

static void TestKnownAttacks(void)
{
    // Unix and relative traversal
    ExpectName(@"../../etc/passwd", @"passwd");
    ExpectName(@"../../Library/LaunchAgents/evil.plist", @"evil.plist");
    ExpectName(@"/etc/cron.d/evil", @"evil");
    ExpectName(@"~/.ssh/authorized_keys", @"authorized_keys");
    ExpectName(@"a/../../b", @"b");
    ExpectName(@"sub/dir/file.txt", @"file.txt");
    ExpectName(@"trailing/slash/", @"slash");

    // Windows-style separators
    ExpectName(@"..\\..\\Windows\\system32\\x.dll", @"x.dll");
    ExpectName(@"C:\\Users\\a\\b.txt", @"b.txt");
    ExpectName(@"mixed/..\\../name.bin", @"name.bin");

    // HFS-style separator
    ExpectName(@"Macintosh HD:Users:a:file.txt", @"Macintosh HD_Users_a_file.txt");

    // Names that are only dots, empty or whitespace
    ExpectName(@"", @"download");
    ExpectName(@".", @"download");
    ExpectName(@"..", @"download");
    ExpectName(@"...", @"download");
    ExpectName(@"/", @"download");
    ExpectName(@"//", @"download");
    ExpectName(@"\\", @"download");
    ExpectName(@"   ", @"download");
    ExpectName(@"../", @"download");
    ExpectName(@"..\\", @"download");

    // Hidden files become visible names
    ExpectName(@".bashrc", @"bashrc");
    ExpectName(@"..hidden", @"hidden");
    ExpectName(@"../.zshrc", @"zshrc");

    // Embedded NUL and control characters (C-string truncation tricks)
    ExpectName([NSString stringWithFormat:@"evil.txt%C.png", (unichar)0], @"evil.txt.png");
    ExpectName(@"a\nb\tc\rd.txt", @"abcd.txt");
    ExpectName([NSString stringWithFormat:@"x%Cy", (unichar)0x7F], @"xy");

    // Right-to-left override extension spoofing: "photo<RLO>gpj.exe" displays as "photoexe.jpg"
    ExpectName([NSString stringWithFormat:@"photo%Cgpj.exe", (unichar)0x202E], @"photogpj.exe");
    ExpectName([NSString stringWithFormat:@"a%Cb%Cc", (unichar)0x200B, (unichar)0xFEFF], @"abc");

    // Leading and trailing whitespace
    ExpectName(@"  report.pdf  ", @"report.pdf");
}

static void TestLegitimateNamesSurvive(void)
{
    ExpectName(@"report.pdf", @"report.pdf");
    ExpectName(@"archive.tar.gz", @"archive.tar.gz");
    ExpectName(@"my file (1).txt", @"my file (1).txt");
    ExpectName(@"résumé.docx", @"résumé.docx");
    ExpectName(@"日本語のファイル.txt", @"日本語のファイル.txt");
    ExpectName(@"emoji 🎉.png", @"emoji 🎉.png");
    ExpectName(@"no_extension", @"no_extension");
    ExpectName(@"UPPER.TXT", @"UPPER.TXT");
}

static void TestLengthLimits(void)
{
    NSString* longBase = [@"" stringByPaddingToLength:500 withString:@"a" startingAtIndex:0];

    NSString* out = Sanitize([longBase stringByAppendingString:@".txt"]);
    Check([out lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 200, @"ascii length");
    Check([out hasSuffix:@".txt"], @"extension kept: %@", out);

    // Multi-byte: truncation must not split a character
    NSString* multibyte = [[@"" stringByPaddingToLength:300 withString:@"é" startingAtIndex:0]
                           stringByAppendingString:@".txt"];
    out = Sanitize(multibyte);
    Check([out lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 200, @"multibyte length");
    Check([out hasSuffix:@".txt"], @"multibyte extension kept: %@", out);
    Check([out dataUsingEncoding:NSUTF8StringEncoding] != nil, @"multibyte still valid");

    // Astral characters (surrogate pairs) must not be cut in half
    NSString* astral = [@"" stringByPaddingToLength:300 withString:@"🎉" startingAtIndex:0];
    out = Sanitize(astral);
    Check([out lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 200, @"astral length");
    Check([out dataUsingEncoding:NSUTF8StringEncoding] != nil, @"astral valid UTF-8");

    // A huge "extension" is treated as part of the name
    NSString* hugeExt = [@"a." stringByAppendingString:[@"" stringByPaddingToLength:300 withString:@"b" startingAtIndex:0]];
    out = Sanitize(hugeExt);
    Check(out.length > 0 && [out lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 200, @"huge extension");

    // Very long traversal string
    NSMutableString* deep = [NSMutableString string];
    for (int i = 0; i < 2000; ++i) [deep appendString:@"../"];
    [deep appendString:@"etc/passwd"];
    ExpectName(deep, @"passwd");
}

static void TestContainment(void)
{
    NSString* dir = @"/tmp/lc-dcc-downloads";

    Check([@"/tmp/lc-dcc-downloads/file" lcf_isDirectChildOfDirectory:dir], @"plain child");
    Check([@"/tmp/lc-dcc-downloads/__download__x.txt" lcf_isDirectChildOfDirectory:dir], @"prefixed child");
    Check([@"/tmp/lc-dcc-downloads//file" lcf_isDirectChildOfDirectory:dir], @"double slash child");

    Check(![@"/tmp/lc-dcc-downloads/../file" lcf_isDirectChildOfDirectory:dir], @"dotdot escape");
    Check(![@"/tmp/lc-dcc-downloads/../../etc/passwd" lcf_isDirectChildOfDirectory:dir], @"deep escape");
    Check(![@"/tmp/lc-dcc-downloads/sub/file" lcf_isDirectChildOfDirectory:dir], @"nested is not direct");
    Check(![@"/tmp/lc-dcc-downloads-evil/file" lcf_isDirectChildOfDirectory:dir], @"sibling with shared prefix");
    Check(![@"/tmp/lc-dcc-downloads" lcf_isDirectChildOfDirectory:dir], @"directory itself");
    Check(![@"/tmp/lc-dcc-downloads/.." lcf_isDirectChildOfDirectory:dir], @"dotdot name");
    Check(![@"/tmp/lc-dcc-downloads/." lcf_isDirectChildOfDirectory:dir], @"dot name");
    Check(![@"/etc/passwd" lcf_isDirectChildOfDirectory:dir], @"unrelated path");
    Check(![@"/tmp/lc-dcc-downloads/file" lcf_isDirectChildOfDirectory:@""], @"empty directory");

    // The pre-fix behavior, demonstrated: the raw name escapes, the sanitized one does not.
    // (The in-progress prefix glues onto the first "..", so the attacker needs one extra.)
    NSString* raw = @"../../../evil.txt";
    NSString* unsafe = [dir stringByAppendingPathComponent:[@"__download__" stringByAppendingString:raw]];
    Check(![unsafe lcf_isDirectChildOfDirectory:dir], @"raw peer name must be detected as escaping");
    NSString* safe = [dir stringByAppendingPathComponent:[@"__download__" stringByAppendingString:Sanitize(raw)]];
    Check([safe lcf_isDirectChildOfDirectory:dir], @"sanitized name must stay inside");
}

static void TestInvariantsOnFixedInputs(void)
{
    NSArray* inputs = @[
        @"", @".", @"..", @"../", @"/..", @"a/../b", @"....//....//x", @"%2e%2e%2fetc",
        @"..%2f..%2fetc", @"\\\\server\\share\\x", @"CON", @"file\u202Etxt.exe", U(0), @"\n",
        @"a:b:c", @"..:..:x", @"/.", @"/./", @" / ", @"\t..\t/\t..\t",
    ];
    for (NSString* input in inputs) CheckInvariants(input);
}

static void TestInvariantsOnRandomInputs(void)
{
    // Deterministic fuzz over an alphabet heavy on separators, dots and hostile characters.
    NSArray* alphabet = @[
        @"a", @"b", @"Z", @"0", @".", @".", @".", @"/", @"/", @"\\", @":", @" ", @"\t", @"\n",
        @"~", @"%", @"-", @"_", U(0), U(0x7F), U(0x85), @"\u200B", @"\u202E", @"\u2066",
        @"\uFEFF", @"é", @"日", @"🎉", @"..", @"../", @"..\\",
    ];
    srandom(20240607);
    for (int n = 0; n < 20000; ++n) {
        NSMutableString* s = [NSMutableString string];
        int len = (int)(random() % 40);
        for (int i = 0; i < len; ++i) {
            [s appendString:[alphabet objectAtIndex:(NSUInteger)(random() % alphabet.count)]];
        }
        CheckInvariants(s);
    }
}

static void TestRealFileSystemContainment(void)
{
    // Resolve through the real file system: nothing may be created outside the download directory.
    NSFileManager* fm = [NSFileManager defaultManager];
    NSString* root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat:@"lc-dcc-test-%d", (int)getpid()]];
    NSString* downloads = [root stringByAppendingPathComponent:@"a/b/Downloads"];
    [fm createDirectoryAtPath:downloads withIntermediateDirectories:YES attributes:nil error:NULL];

    NSArray* attacks = @[@"../../../escaped.txt", @"../escaped.txt", @"/tmp/lc-escaped-abs.txt",
                         @"..\\..\\escaped.txt", @"x/../../escaped.txt"];
    for (NSString* attack in attacks) {
        NSString* target = [downloads stringByAppendingPathComponent:
                            [@"__download__" stringByAppendingString:Sanitize(attack)]];
        Check([target lcf_isDirectChildOfDirectory:downloads], @"attack %@ escapes", attack);
        [fm createFileAtPath:target contents:[NSData data] attributes:nil];
    }

    NSArray* entries = [fm contentsOfDirectoryAtPath:[root stringByAppendingPathComponent:@"a"] error:NULL];
    Check([entries isEqualToArray:@[@"b"]], @"unexpected entries above Downloads: %@", entries);
    entries = [fm contentsOfDirectoryAtPath:[root stringByAppendingPathComponent:@"a/b"] error:NULL];
    Check([entries isEqualToArray:@[@"Downloads"]], @"unexpected entries beside Downloads: %@", entries);
    Check(![fm fileExistsAtPath:@"/tmp/lc-escaped-abs.txt"], @"absolute-path attack wrote outside");
    Check([[fm contentsOfDirectoryAtPath:downloads error:NULL] count] > 0, @"nothing was written inside");

    // A symlinked download folder (e.g. Downloads relocated to another volume) must still work.
    NSString* realDir = [root stringByAppendingPathComponent:@"real"];
    NSString* linkDir = [root stringByAppendingPathComponent:@"link"];
    [fm createDirectoryAtPath:realDir withIntermediateDirectories:YES attributes:nil error:NULL];
    [fm createSymbolicLinkAtPath:linkDir withDestinationPath:realDir error:NULL];
    NSString* viaLink = [linkDir stringByAppendingPathComponent:@"__download__report.pdf"];
    Check([viaLink lcf_isDirectChildOfDirectory:linkDir], @"symlinked download folder rejected");
    Check([viaLink lcf_isDirectChildOfDirectory:[linkDir stringByAppendingString:@"/"]], @"trailing slash directory rejected");

    [fm removeItemAtPath:root error:NULL];
}

int main(void)
{
    @autoreleasepool {
        TestKnownAttacks();
        TestLegitimateNamesSurvive();
        TestLengthLimits();
        TestContainment();
        TestInvariantsOnFixedInputs();
        TestInvariantsOnRandomInputs();
        TestRealFileSystemContainment();

        if (failures) {
            NSLog(@"%d check(s) failed", failures);
            return 1;
        }
        NSLog(@"DCCFileNameTests passed");
    }
    return 0;
}
