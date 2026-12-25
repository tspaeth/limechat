// LimeChat is copyrighted free software by Satoshi Nakagawa <psychs AT limechat DOT net>.
// You can redistribute it and/or modify it under the terms of the GPL version 2 (see the file GPL.txt).

#import "URLOpener.h"
#import "Preferences.h"
#import "NSStringHelper.h"


@implementation URLOpener

// Only hand links with a known-safe scheme to the system; a chat message must not be
// able to launch file:, custom application schemes or similar handlers.
static BOOL IsOpenable(NSURL* url)
{
    if ([url.scheme lcf_isOpenableLinkScheme]) return YES;
    NSBeep();
    return NO;
}

+ (void)open:(NSURL*)url
{
    if (!IsOpenable(url)) return;

    NSWorkspace* ws = [NSWorkspace sharedWorkspace];

    if ([Preferences openBrowserInBackground]) {
        [ws openURLs:[NSArray arrayWithObject:url] withAppBundleIdentifier:nil options:NSWorkspaceLaunchWithoutActivation additionalEventParamDescriptor:nil launchIdentifiers:nil];
    }
    else {
        [ws openURL:url];
    }
}

+ (void)openAndActivate:(NSURL*)url
{
    if (!IsOpenable(url)) return;

    [[NSWorkspace sharedWorkspace] openURL:url];
}

@end
