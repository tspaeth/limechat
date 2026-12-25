// LimeChat is copyrighted free software by Satoshi Nakagawa <psychs AT limechat DOT net>.
// You can redistribute it and/or modify it under the terms of the GPL version 2 (see the file GPL.txt).

// Tests for the checks that decide which DCC peer addresses are refused and which URL
// schemes links in the log may open.

#import <Foundation/Foundation.h>
#import "NSStringHelper.h"


static int failures = 0;

#define Check(cond, ...) do { \
    if (!(cond)) { \
        ++failures; \
        NSLog(@"FAIL (line %d): %@", __LINE__, [NSString stringWithFormat:__VA_ARGS__]); \
    } \
} while (0)

static void ExpectRestricted(NSString* host)
{
    Check([host lcf_isRestrictedDCCHost], @"%@ should be restricted", host);
}

static void ExpectAllowed(NSString* host)
{
    Check(![host lcf_isRestrictedDCCHost], @"%@ should be allowed", host);
}

static void TestRestrictedHosts(void)
{
    // IPv4: this network, loopback, link-local, multicast, reserved, broadcast
    for (NSString* h in @[@"0.0.0.0", @"0.1.2.3", @"127.0.0.1", @"127.255.255.254",
                          @"169.254.0.1", @"169.254.169.254", @"224.0.0.1", @"239.255.255.255",
                          @"240.0.0.1", @"255.255.255.255"]) {
        ExpectRestricted(h);
    }

    // Names for the local machine
    for (NSString* h in @[@"localhost", @"LOCALHOST", @"LocalHost", @"foo.localhost", @"a.b.localhost",
                          @"  localhost  "]) {
        ExpectRestricted(h);
    }

    // IPv6
    for (NSString* h in @[@"::", @"::1", @"[::1]", @"fe80::1", @"FE80::1", @"fe80::1%en0", @"febf::1",
                          @"ff02::1", @"ff00::", @"::ffff:127.0.0.1", @"::ffff:169.254.1.1",
                          @"::ffff:0.0.0.0", @"::127.0.0.1", @"64:ff9b::7f00:1"]) {
        ExpectRestricted(h);
    }

    // Legacy IPv4 spellings that the system resolver accepts
    for (NSString* h in @[@"127.1", @"0x7f.1", @"0177.0.0.1", @"2130706433", @"0x7f000001", @"0", @"0x0"]) {
        ExpectRestricted(h);
    }

    // Nothing, or a NUL hiding the rest of the name
    ExpectRestricted(@"");
    ExpectRestricted(@"   ");
    ExpectRestricted([NSString stringWithFormat:@"127.0.0.1%Cexample.com", (unichar)0]);
    ExpectRestricted([NSString stringWithFormat:@"example.com%C", (unichar)0]);
}

static void TestAllowedHosts(void)
{
    // Public and private LAN addresses stay usable
    for (NSString* h in @[@"1.2.3.4", @"8.8.8.8", @"93.184.216.34", @"10.0.0.2", @"172.16.5.4",
                          @"192.168.1.5", @"223.255.255.255", @"126.255.255.255", @"128.0.0.1",
                          @"168.254.0.1", @"169.253.1.1", @"169.255.0.1"]) {
        ExpectAllowed(h);
    }

    for (NSString* h in @[@"example.com", @"irc.example.org", @"my-host.local", @"localhost.example.com",
                          @"notlocalhost", @"a.localhost.net"]) {
        ExpectAllowed(h);
    }

    for (NSString* h in @[@"2001:db8::1", @"2606:4700::1111", @"fc00::1", @"fd12:3456:789a::1",
                          @"fec0::1", @"::ffff:8.8.8.8", @"::ffff:192.168.1.5", @"64:ff9b::808:808"]) {
        ExpectAllowed(h);
    }
}

static void TestLinkSchemes(void)
{
    for (NSString* scheme in @[@"http", @"https", @"HTTP", @"HtTpS", @"ftp", @"itms", @"afp", @"irc",
                               @"ircs", @"mailto", @"Mailto"]) {
        Check([scheme lcf_isOpenableLinkScheme], @"%@ should be openable", scheme);
    }

    for (NSString* scheme in @[@"file", @"javascript", @"data", @"vbscript", @"ssh", @"telnet", @"smb",
                               @"vnc", @"ftps", @"sftp", @"x-apple.systempreferences", @"applescript",
                               @"itms-services", @"tel", @"sms", @"facetime", @"about", @"blob", @"",
                               @" http", @"http ", @"ht tp", @"http\n", @"https:", @"http/", @"httpx"]) {
        Check(![scheme lcf_isOpenableLinkScheme], @"'%@' must not be openable", scheme);
    }

    // A URL without a scheme yields nil, which must also be refused
    NSString* none = nil;
    Check(![none lcf_isOpenableLinkScheme], @"nil scheme must not be openable");

    // End to end with real URLs
    Check([[[NSURL URLWithString:@"https://example.com/a"] scheme] lcf_isOpenableLinkScheme], @"https URL");
    Check(![[[NSURL URLWithString:@"file:///etc/passwd"] scheme] lcf_isOpenableLinkScheme], @"file URL");
    Check(![[[NSURL URLWithString:@"javascript:alert(1)"] scheme] lcf_isOpenableLinkScheme], @"javascript URL");
    Check(![[[NSURL URLWithString:@"/relative/path"] scheme] lcf_isOpenableLinkScheme], @"relative URL");
}

int main(void)
{
    @autoreleasepool {
        TestRestrictedHosts();
        TestAllowedHosts();
        TestLinkSchemes();

        if (failures) {
            NSLog(@"%d check(s) failed", failures);
            return 1;
        }
        NSLog(@"NetworkSafetyTests passed");
    }
    return 0;
}
