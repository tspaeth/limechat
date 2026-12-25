// LimeChat is copyrighted free software by Satoshi Nakagawa <psychs AT limechat DOT net>.
// You can redistribute it and/or modify it under the terms of the GPL version 2 (see the file GPL.txt).

#import "NSStringHelper.h"
#import "UnicodeHelper.h"
#import <arpa/inet.h>
#import <string.h>


#define LF  (0xa)
#define CR  (0xd)


@implementation NSString (NSStringHelper)

- (const UniChar*)getCharactersBuffer
{
    NSUInteger len = self.length;
    const UniChar* buffer = CFStringGetCharactersPtr((CFStringRef)self);
    if (!buffer) {
        NSMutableData* data = [NSMutableData dataWithLength:len * sizeof(UniChar)];
        if (!data) return NULL;
        [self getCharacters:[data mutableBytes] range:NSMakeRange(0, len)];
        buffer = [data bytes];
        if (!buffer) return NULL;
    }
    return buffer;
}

- (BOOL)isEqualNoCase:(NSString*)other
{
    return [self caseInsensitiveCompare:other] == NSOrderedSame;
}

- (BOOL)contains:(NSString*)str
{
    NSRange r = [self rangeOfString:str];
    return r.location != NSNotFound;
}

- (BOOL)containsIgnoringCase:(NSString*)str
{
    NSRange r = [self rangeOfString:str options:NSCaseInsensitiveSearch];
    return r.location != NSNotFound;
}

- (int)findCharacter:(UniChar)c
{
    return [self findCharacter:c start:0];
}

- (int)findCharacter:(UniChar)c start:(int)start
{
    NSRange r = [self rangeOfCharacterFromSet:[NSCharacterSet characterSetWithRange:NSMakeRange(c, 1)] options:0 range:NSMakeRange(start, [self length] - start)];
    if (r.location != NSNotFound) {
        return r.location;
    }
    else {
        return -1;
    }
}

- (NSArray*)split:(NSString*)delimiter
{
    NSMutableArray* ary = [NSMutableArray array];
    int start = 0;

    while (start < self.length) {
        NSRange r = [self rangeOfString:delimiter options:0 range:NSMakeRange(start, self.length-start)];
        if (r.location == NSNotFound) break;
        [ary addObject:[self substringWithRange:NSMakeRange(start, r.location - start)]];
        start = NSMaxRange(r);
    }

    if (start < self.length) {
        [ary addObject:[self substringWithRange:NSMakeRange(start, self.length - start)]];
    }

    return ary;
}

- (NSArray*)splitIntoLines
{
    int len = self.length;
    const UniChar* buf = [self getCharactersBuffer];
    if (!buf) {
        return [NSArray array];
    }

    NSMutableArray* lines = [NSMutableArray array];
    int start = 0;

    for (int i=0; i<len; ++i) {
        UniChar c = buf[i];
        if (c == LF || c == CR) {
            int pos = i;
            if (c == CR && i+1 < len) {
                UniChar next = buf[i+1];
                if (next == LF) {
                    ++i;
                }
            }

            NSString* s = [[NSString alloc] initWithCharacters:buf+start length:pos - start];
            [lines addObject:s];

            start = i + 1;
        }
    }

    NSString* s = [[NSString alloc] initWithCharacters:buf+start length:len - start];
    [lines addObject:s];

    return lines;
}

- (NSString*)trim
{
    return [self stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (BOOL)isNumericOnly
{
    NSUInteger len = self.length;
    if (!len) return NO;

    const UniChar* buffer = [self getCharactersBuffer];
    if (!buffer) return NO;

    for (NSInteger i=0; i<len; ++i) {
        UniChar c = buffer[i];
        if (!(IsNumeric(c))) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)isAlphaNumOnly
{
    NSUInteger len = self.length;
    if (!len) return NO;

    const UniChar* buffer = [self getCharactersBuffer];
    if (!buffer) return NO;

    for (NSInteger i=0; i<len; ++i) {
        UniChar c = buffer[i];
        if (!(IsAlphaNum(c))) {
            return NO;
        }
    }
    return YES;
}

static BOOL isUnicharDigit(unichar c)
{
    return '0' <= c && c <= '9';
}

- (NSString*)safeUsername
{
    int len = self.length;
    const UniChar* buf = [self getCharactersBuffer];

    UniChar dest[len];
    int n = 0;

    for (int i=0; i<len; i++) {
        UniChar c = buf[i];
        if (IsWordLetter(c)) {
            dest[n++] = c;
        }
        else {
            dest[n++] = '_';
        }
    }

    return [[NSString alloc] initWithCharacters:dest length:n];
}

- (NSString*)safeFileName
{
    NSString* s = [self stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    return [s stringByReplacingOccurrencesOfString:@":" withString:@"_"];
}

// Maximum UTF-8 length of a sanitized download name. File systems allow 255 bytes
// per component; the rest is headroom for the in-progress prefix and the
// "_N" suffix added when a name is already taken.
#define LCF_MAX_DOWNLOAD_NAME_BYTES     200
#define LCF_MAX_DOWNLOAD_EXTENSION_BYTES 32
#define LCF_FALLBACK_DOWNLOAD_NAME      @"download"

static BOOL LCFIsHostileFileNameCharacter(unichar c)
{
    if (c < 0x20 || c == 0x7F) return YES;          // C0 controls, DEL (includes NUL)
    if (c >= 0x80 && c <= 0x9F) return YES;         // C1 controls
    if (c >= 0x200B && c <= 0x200F) return YES;     // zero-width and directional marks
    if (c >= 0x2028 && c <= 0x202E) return YES;     // line/paragraph separators, bidi embedding/override
    if (c >= 0x2060 && c <= 0x2069) return YES;     // word joiner, invisible operators, bidi isolates
    if (c == 0xFEFF) return YES;                    // BOM / zero-width no-break space
    return NO;
}

// Strips leading dots and whitespace together (so ". ." cannot leave a "." behind)
// and trailing whitespace.
static NSString* LCFNormalizeDownloadName(NSString* name)
{
    NSCharacterSet* spaces = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSUInteger start = 0;
    NSUInteger end = name.length;
    while (start < end) {
        unichar c = [name characterAtIndex:start];
        if (c != '.' && ![spaces characterIsMember:c]) break;
        ++start;
    }
    while (end > start && [spaces characterIsMember:[name characterAtIndex:end - 1]]) --end;
    return [name substringWithRange:NSMakeRange(start, end - start)];
}

// Turns an untrusted, peer-supplied file name into a single safe path component.
// Never returns nil or an empty string.
- (NSString*)lcf_sanitizedDownloadFileName
{
    // Keep only the last non-empty component, treating both separators as such,
    // since DCC peers may be on any platform.
    NSArray* parts = [self componentsSeparatedByCharactersInSet:
                      [NSCharacterSet characterSetWithCharactersInString:@"/\\"]];
    NSString* name = @"";
    for (NSString* part in [parts reverseObjectEnumerator]) {
        if (part.length) {
            name = part;
            break;
        }
    }

    NSMutableString* clean = [NSMutableString stringWithCapacity:name.length];
    for (NSUInteger i = 0; i < name.length; ++i) {
        unichar c = [name characterAtIndex:i];
        if (LCFIsHostileFileNameCharacter(c)) continue;
        if (c == ':') c = '_';
        [clean appendFormat:@"%C", c];
    }

    // No hidden files, ".", or "..".
    NSString* result = LCFNormalizeDownloadName(clean);

    // Bound the length without splitting a character, keeping the extension if it is sane.
    if ([result lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > LCF_MAX_DOWNLOAD_NAME_BYTES) {
        NSString* ext = [result pathExtension];
        NSString* base = [result stringByDeletingPathExtension];
        if (!ext.length || [ext lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > LCF_MAX_DOWNLOAD_EXTENSION_BYTES) {
            base = result;
            ext = @"";
        }
        NSString* suffix = ext.length ? [@"." stringByAppendingString:ext] : @"";
        NSUInteger suffixBytes = [suffix lengthOfBytesUsingEncoding:NSUTF8StringEncoding];

        while (base.length && [base lengthOfBytesUsingEncoding:NSUTF8StringEncoding] + suffixBytes > LCF_MAX_DOWNLOAD_NAME_BYTES) {
            NSRange last = [base rangeOfComposedCharacterSequenceAtIndex:base.length - 1];
            base = [base substringToIndex:last.location];
        }
        result = LCFNormalizeDownloadName([base stringByAppendingString:suffix]);
    }

    return result.length ? result : LCF_FALLBACK_DOWNLOAD_NAME;
}

// Collapses ".", ".." and empty components without touching the file system, so
// symlinked folders (for example a relocated Downloads) compare equal to themselves.
static NSArray* LCFLexicalPathComponents(NSString* path)
{
    NSMutableArray* result = [NSMutableArray array];
    for (NSString* component in [path pathComponents]) {
        if ([component isEqualToString:@"/"]) {
            if (!result.count) [result addObject:component];
            continue;
        }
        if (!component.length || [component isEqualToString:@"."]) continue;
        if ([component isEqualToString:@".."]) {
            NSString* last = result.lastObject;
            if (!last || [last isEqualToString:@".."]) [result addObject:component];
            else if (![last isEqualToString:@"/"]) [result removeLastObject];
            continue;
        }
        [result addObject:component];
    }
    return result;
}

// YES only if the receiver is, lexically, a file directly inside `directory`.
- (BOOL)lcf_isDirectChildOfDirectory:(NSString*)directory
{
    if (!directory.length) return NO;

    NSArray* child = LCFLexicalPathComponents(self);
    NSArray* parent = LCFLexicalPathComponents(directory);
    if (!parent.count || child.count != parent.count + 1) return NO;

    for (NSUInteger i = 0; i < parent.count; ++i) {
        if (![[child objectAtIndex:i] isEqualToString:[parent objectAtIndex:i]]) return NO;
    }

    NSString* last = child.lastObject;
    return ![last isEqualToString:@".."] && ![last isEqualToString:@"/"];
}

// Addresses a DCC peer must not make this client connect to: unspecified, loopback,
// link-local, multicast and reserved ranges. Private (RFC 1918 / unique local)
// ranges stay allowed because file transfers inside a LAN are legitimate.
static BOOL LCFIsRestrictedIPv4(uint32_t v)
{
    uint32_t a = v >> 24;
    if (a == 0 || a == 127) return YES;                 // "this network", loopback
    if (a == 169 && ((v >> 16) & 0xFF) == 254) return YES; // link-local
    if (a >= 224) return YES;                           // multicast, reserved, broadcast
    return NO;
}

static BOOL LCFIsRestrictedIPv6(const struct in6_addr* addr)
{
    const unsigned char* b = addr->s6_addr;
    static const unsigned char zeros[12] = {0};

    // ::, ::1 and the deprecated IPv4-compatible form ::a.b.c.d
    if (memcmp(b, zeros, 12) == 0) {
        return LCFIsRestrictedIPv4(((uint32_t)b[12] << 24) | ((uint32_t)b[13] << 16) | ((uint32_t)b[14] << 8) | b[15]);
    }
    // IPv4-mapped ::ffff:a.b.c.d
    static const unsigned char mappedPrefix[12] = {0,0,0,0,0,0,0,0,0,0,0xFF,0xFF};
    if (memcmp(b, mappedPrefix, 12) == 0) {
        return LCFIsRestrictedIPv4(((uint32_t)b[12] << 24) | ((uint32_t)b[13] << 16) | ((uint32_t)b[14] << 8) | b[15]);
    }
    // NAT64 64:ff9b::/96 embeds an IPv4 address in the same way
    static const unsigned char nat64Prefix[12] = {0x00,0x64,0xFF,0x9B,0,0,0,0,0,0,0,0};
    if (memcmp(b, nat64Prefix, 12) == 0) {
        return LCFIsRestrictedIPv4(((uint32_t)b[12] << 24) | ((uint32_t)b[13] << 16) | ((uint32_t)b[14] << 8) | b[15]);
    }
    if (b[0] == 0xFE && (b[1] & 0xC0) == 0x80) return YES;  // fe80::/10 link-local
    if (b[0] == 0xFF) return YES;                           // ff00::/8 multicast
    return NO;
}

// YES if the receiver, taken as the host of a DCC transfer, is a name or address that
// must be refused. Hostnames are not resolved here, so a name that merely resolves to
// a restricted address is not caught; only literals and "localhost" are.
- (BOOL)lcf_isRestrictedDCCHost
{
    NSString* host = [[self stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    if ([host hasPrefix:@"["] && [host hasSuffix:@"]"] && host.length >= 2) {
        host = [host substringWithRange:NSMakeRange(1, host.length - 2)];
    }
    NSRange zone = [host rangeOfString:@"%"];
    if (zone.location != NSNotFound) host = [host substringToIndex:zone.location];

    if (!host.length) return YES;
    if ([host isEqualToString:@"localhost"] || [host hasSuffix:@".localhost"]) return YES;

    const char* cstr = [host UTF8String];
    if (!cstr) return YES;
    // An embedded NUL would make the checks below see only part of the name.
    if (strlen(cstr) != [host lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) return YES;

    struct in6_addr a6;
    if (inet_pton(AF_INET6, cstr, &a6) == 1) {
        return LCFIsRestrictedIPv6(&a6);
    }

    // inet_aton also accepts the legacy shorthand forms ("127.1", "0x7f.1", "2130706433")
    // that the system resolver treats as IPv4 addresses.
    struct in_addr a4;
    if (inet_aton(cstr, &a4) != 0) {
        return LCFIsRestrictedIPv4(ntohl(a4.s_addr));
    }
    return NO;
}

// YES if the receiver, taken as a URL scheme, is one links in the log may open.
// The log only turns http, https, ftp, itms and afp text into links; irc, ircs and
// mailto are allowed for links created elsewhere. Anything else (file, javascript,
// ssh, custom application schemes, ...) is refused.
- (BOOL)lcf_isOpenableLinkScheme
{
    static NSSet* allowed;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        allowed = [NSSet setWithObjects:@"http", @"https", @"ftp", @"itms", @"afp", @"irc", @"ircs", @"mailto", nil];
    });
    return [allowed containsObject:[self lowercaseString]];
}

- (NSString*)stripMIRCEffects
{
    int len = self.length;
    if (len == 0) return self;

    const UniChar* src = [self getCharactersBuffer];
    if (!src) return self;

    UniChar buf[len];
    int pos = 0;

    for (int i=0; i<len; i++) {
        unichar c = src[i];
        if (c < 0x20) {
            switch (c) {
                case 0x2:
                case 0xf:
                case 0x16:
                case 0x1f:
                    break;
                case 0x3:
                    //
                    // colors
                    //
                    if (i+1 >= len) continue;
                    unichar d = src[i+1];
                    if (!isUnicharDigit(d)) continue;
                    i++;

                    if (i+1 >= len) continue;
                    unichar e = src[i+1];
                    if (!isUnicharDigit(e) && e != ',') continue;
                    i++;
                    BOOL comma = (e == ',');

                    if (!comma) {
                        if (i+1 >= len) continue;
                        unichar f = src[i+1];
                        if (f != ',') continue;
                        i++;
                    }

                    if (i+1 >= len) continue;
                    unichar g = src[i+1];
                    if (!isUnicharDigit(g)) continue;
                    i++;

                    if (i+1 >= len) continue;
                    unichar h = src[i+1];
                    if (!isUnicharDigit(h)) continue;
                    i++;
                    break;
                default:
                    buf[pos++] = c;
                    break;
            }
        }
        else {
            buf[pos++] = c;
        }
    }

    return [[NSString alloc] initWithCharacters:buf length:pos];
}

- (BOOL)isChannelName
{
    if (self.length == 0) return NO;
    UniChar c = [self characterAtIndex:0];
    return c == '#' || c == '&' || c == '+' || c == '!' || c == '~';
}

- (BOOL)isModeChannelName
{
    if (self.length == 0) return NO;
    UniChar c = [self characterAtIndex:0];
    return c == '#' || c == '&' || c == '!';
}

- (NSString*)canonicalName
{
    return [self lowercaseString];
}

- (NSRange)rangeOfUrl
{
    return [self rangeOfUrlStart:0];
}

- (NSRange)rangeOfUrlStart:(int)start
{
    if (self.length <= start) {
        return NSMakeRange(NSNotFound, 0);
    }

    static NSRegularExpression* regex = nil;
    if (!regex) {
        NSString* pattern = @"(?<![a-z0-9_])(https?|ftp|itms|afp)://([^\\s!\"#$\\&'()*+,/;<=>?\\[\\\\\\]\\^_`{|}　、，。．・…]+)(/[^\\s\"`<>　、，。．・…]*)?";
        regex = [[NSRegularExpression alloc] initWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:NULL];
    }

    NSTextCheckingResult* result = [regex firstMatchInString:self options:0 range:NSMakeRange(start, self.length - start)];
    if (!result || result.numberOfRanges < 4) {
        return NSMakeRange(NSNotFound, 0);
    }

    NSRange r = [result rangeAtIndex:0];

    // exclude non ASCII characters from URLs except for wikipedia
    NSString* host = [[self substringWithRange:[result rangeAtIndex:2]] lowercaseString];
    if (![host hasSuffix:@"wikipedia.org"]) {
        NSRange pathRange = [result rangeAtIndex:3];
        if (pathRange.length) {
            static NSRegularExpression* pathRegex = nil;
            if (!pathRegex) {
                NSString* pathPattern = @"^/[a-zA-Z0-9\\-._~!#$%&'()*+,-./:;=?@\\[\\]]*";
                pathRegex = [[NSRegularExpression alloc] initWithPattern:pathPattern options:0 error:NULL];
            }

            NSString* path = [self substringWithRange:pathRange];
            NSRange newPathRange = [pathRegex rangeOfFirstMatchInString:path options:0 range:NSMakeRange(0, path.length)];
            if (newPathRange.location != NSNotFound) {
                int delta = pathRange.length - newPathRange.length;
                if (delta > 0) {
                    r.length -= delta;
                }
            }
        }
    }

    NSString* url = [self substringWithRange:r];
    int len = url.length;
    const UniChar* buf = [url getCharactersBuffer];
    if (!buf) {
        return NSMakeRange(NSNotFound, 0);
    }

    int paren = 0;

    for (int i=0; i<len; ++i) {
        UniChar c = buf[i];
        if (c == ')') {
            --paren;
        }
        else if (c == '(') {
            ++paren;
        }
    }

    if (paren < 0) {
        // too much ')'
        for (int i=len-1; i>=0; --i) {
            UniChar c = buf[i];
            if (c == ')') {
                ++paren;
                if (paren == 0) {
                    len = i;
                    r.length = len;
                    break;
                }
            }
            else if (c == '(') {
                --paren;
            }
        }
    }

    for (int i=len-1; i>=0; --i) {
        UniChar c = buf[i];
        if (c == '.' || c == ',' || c == '?') {
            ;
        }
        else {
            len = i + 1;
            r.length = len;
            break;
        }
    }

    return r;
}

- (NSRange)rangeOfAddress
{
    return [self rangeOfAddressStart:0];
}

- (NSRange)rangeOfAddressStart:(int)start
{
    int len = self.length;
    if (len <= start) {
        return NSMakeRange(NSNotFound, 0);
    }

    static NSRegularExpression* regex = nil;
    if (!regex) {
        NSString* pattern = @"([a-zA-Z0-9]([-a-zA-Z0-9]*[a-zA-Z0-9])?\\.)([a-zA-Z0-9]([-a-zA-Z0-9]*[a-zA-Z0-9])?\\.)+[a-zA-Z]{2,6}|([a-f0-9]{0,4}:){7}[a-f0-9]{0,4}|([0-9]{1,3}\\.){3}[0-9]{1,3}";
        regex = [[NSRegularExpression alloc] initWithPattern:pattern options:0 error:NULL];
    }

    NSRange r = [regex rangeOfFirstMatchInString:self options:0 range:NSMakeRange(start, self.length - start)];
    if (r.location == NSNotFound) {
        return NSMakeRange(NSNotFound, 0);
    }

    int prev = r.location - 1;
    if (0 <= prev && prev < len) {
        // check previous character
        UniChar c = [self characterAtIndex:prev];
        if (IsWordLetter(c)) {
            return [self rangeOfAddressStart:NSMaxRange(r)];
        }
    }

    int next = NSMaxRange(r);
    if (next < len) {
        // check next character
        UniChar c = [self characterAtIndex:next];
        if (IsWordLetter(c)) {
            return [self rangeOfAddressStart:NSMaxRange(r)];
        }
    }

    return r;
}

- (NSRange)rangeOfChannelName
{
    return [self rangeOfChannelNameStart:0];
}

- (NSRange)rangeOfChannelNameStart:(int)start
{
    int len = self.length;
    if (len <= start) {
        return NSMakeRange(NSNotFound, 0);
    }

    static NSRegularExpression* regex = nil;
    if (!regex) {
        NSString* pattern = @"(?<![a-zA-Z0-9_])[#\\&][^ \\t,　]+";
        regex = [[NSRegularExpression alloc] initWithPattern:pattern options:0 error:NULL];
    }

    NSRange r = [regex rangeOfFirstMatchInString:self options:0 range:NSMakeRange(start, self.length - start)];
    if (r.location == NSNotFound) {
        return NSMakeRange(NSNotFound, 0);
    }

    int prev = r.location - 1;
    if (0 <= prev && prev < len) {
        // check previous character
        UniChar c = [self characterAtIndex:prev];
        if (IsWordLetter(c)) {
            return [self rangeOfAddressStart:NSMaxRange(r)];
        }
    }

    int next = NSMaxRange(r);
    if (next < len) {
        // check next character
        UniChar c = [self characterAtIndex:next];
        if (IsWordLetter(c)) {
            return [self rangeOfAddressStart:NSMaxRange(r)];
        }
    }

    return r;
}

- (NSString*)encodeURIComponent
{
    if (!self.length) return @"";

    static const char* characters = "0123456789ABCDEF";

    const char* src = [self UTF8String];
    if (!src) return @"";

    NSUInteger len = [self lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    char buf[len*4];
    char* dest = buf;

    for (NSInteger i=len-1; i>=0; --i) {
        unsigned char c = *src++;
        if (IsWordLetter(c) || c == '-' || c == '.' || c == '~') {
            *dest++ = c;
        }
        else {
            *dest++ = '%';
            *dest++ = characters[c / 16];
            *dest++ = characters[c % 16];
        }
    }

    return [[NSString alloc] initWithBytes:buf length:dest - buf encoding:NSASCIIStringEncoding];
}

- (NSString*)encodeURIFragment
{
    if (!self.length) return @"";

    static const char* characters = "0123456789ABCDEF";

    const char* src = [self UTF8String];
    if (!src) return @"";

    NSUInteger len = [self lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    char buf[len*4];
    char* dest = buf;

    for (NSInteger i=len-1; i>=0; --i) {
        unsigned char c = *src++;
        if (IsWordLetter(c)
            || c == '#'
            || c == '%'
            || c == '&'
            || c == '+'
            || c == ','
            || c == '-'
            || c == '.'
            || c == '/'
            || c == ':'
            || c == ';'
            || c == '='
            || c == '?'
            || c == '@'
            || c == '~') {
            *dest++ = c;
        }
        else {
            *dest++ = '%';
            *dest++ = characters[c / 16];
            *dest++ = characters[c % 16];
        }
    }

    return [[NSString alloc] initWithBytes:buf length:dest - buf encoding:NSASCIIStringEncoding];
}

#define UnicodeIsSpace(c) ({ __typeof__(c) __c = (c); (__c) == 0x9 || (__c) == 0x20 || (__c) == 0xA0 || (__c) == 0x1680 || (__c) == 0x180E || (0x2000 <= (__c) && (__c) <= 0x200A) || (__c) == 0x202F || (__c) == 0x205F || (__c) == 0x3000; })
#define UnicodeIsCombiningMark(c) ({ __typeof__(c) __c = (c); (0x300 <= (__c) && (__c) <= 0x36F) || (0x483 <= (__c) && (__c) <= 0x487) || (__c) == 0x135F || (0x1DC0 <= (__c) && (__c) <= 0x1DFF) || (0x20D0 <= (__c) && (__c) <= 0x20FF) || (0x2DE0 <= (__c) && (__c) <= 0x2DFF) || (0x302A <= (__c) && (__c) <= 0x302D) || (0x3099 <= (__c) && (__c) <= 0x309A) || (0xA67C <= (__c) && (__c) <= 0xA67D) || (0xFE20 <= (__c) && (__c) <= 0xFE2F); })
#define UnicodeIsZeroWidth(c) ({ __typeof__(c) __c = (c); (0x200B <= (__c) && (__c) <= 0x200F) || (0x202A <= (__c) && (__c) <= 0x202E) || (0x2060 <= (__c) && (__c) <= 0x2064) || (0x206A <= (__c) && (__c) <= 0x206F) || (__c) == 0xFEFF || (0xFFF9 <= (__c) && (__c) <= 0xFFFB); })

#define kUnicodeWhiteSquare ((UniChar)0x25A1)

- (NSString*)lcf_stringByRemovingCrashingSequences
{
    NSInteger len = self.length;
    if (!len) {
        return self;
    }

    UniChar buf[len];
    [self getCharacters:buf range:NSMakeRange(0, len)];

    BOOL changed = NO;

    for (NSInteger i=0; i<len; i++) {
        UniChar c = buf[i];
        if (UnicodeIsSpace(c)) {
            NSInteger count = 0;
            NSInteger pos = i + 1;
            for (; pos<len; pos++) {
                UniChar d = buf[pos];
                if (UnicodeIsCombiningMark(d)) {
                    count++;
                } else if (UnicodeIsZeroWidth(d)) {
                    // Ignore
                } else {
                    break;
                }
            }

            if (count >= 3) {
                // Replace with white squares
                changed = YES;
                for (NSInteger j=i+1; j<pos; j++) {
                    buf[j] = kUnicodeWhiteSquare;
                }
                i = pos - 1;
            }
        }
    }

    NSString *result = self;
    if (changed) {
        result = [[NSString alloc] initWithCharacters:buf length:len];
    }
    return result;
}

+ (NSString*)lcf_uuidString
{
    CFUUIDRef uuid = CFUUIDCreate(NULL);
    NSString *uuidString = (__bridge_transfer NSString*)CFUUIDCreateString(NULL, uuid);
    CFRelease(uuid);
    return uuidString;
}

@end


@implementation NSMutableString (NSMutableStringHelper)

- (NSString*)getToken
{
    static NSCharacterSet* spaceSet = nil;
    if (!spaceSet) {
        spaceSet = [NSCharacterSet characterSetWithCharactersInString:@" "];
    }

    NSRange r = [self rangeOfCharacterFromSet:spaceSet];
    if (r.location != NSNotFound) {
        NSString* result = [self substringToIndex:r.location];
        int len = [self length];
        int pos = r.location + 1;
        while (pos < len && [self characterAtIndex:pos] == ' ') {
            pos++;
        }
        [self deleteCharactersInRange:NSMakeRange(0, pos)];
        return result;
    }

    NSString* result = [self copy];
    [self setString:@""];
    return result;
}

- (NSString*)getIgnoreToken
{
    BOOL useAnchor = NO;
    UniChar anchor;
    BOOL escaped = NO;

    int len = [self length];
    for (int i=0; i<len; ++i) {
        UniChar c = [self characterAtIndex:i];

        if (i == 0) {
            if (c == '/') {
                useAnchor = YES;
                anchor = '/';
                continue;
            }
            else if (c == '"') {
                useAnchor = YES;
                anchor = '"';
                continue;
            }
        }

        if (escaped) {
            escaped = NO;
        }
        else if (c == '\\') {
            escaped = YES;
        }
        else if ((useAnchor && c == anchor) || (!useAnchor && c == ' ')) {
            if (useAnchor) {
                ++i;
            }
            NSString* result = [self substringToIndex:i];

            int right;
            for (right=i+1; right<len; ++right) {
                UniChar c = [self characterAtIndex:right];
                if (c != ' ') {
                    break;
                }
            }

            if (len <= right) {
                right = len;
            }

            [self deleteCharactersInRange:NSMakeRange(0, right)];
            return result;
        }
    }

    NSString* result = [self copy];
    [self setString:@""];
    return result;
}

@end
