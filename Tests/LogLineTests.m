// LimeChat is copyrighted free software by Satoshi Nakagawa <psychs AT limechat DOT net>.
// You can redistribute it and/or modify it under the terms of the GPL version 2 (see the file GPL.txt).

#import <Cocoa/Cocoa.h>
#import "LogLine.h"


static void Assert(BOOL condition, NSString* message)
{
    if (!condition) {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}


int main(void)
{
    @autoreleasepool {
        LogLine* line = [LogLine new];

        line.lineType = LINE_TYPE_JOIN;
        line.body = @"Someone joined";
        Assert(line.isHistoryEventMessage, @"JOIN is an event message");

        line.lineType = LINE_TYPE_PART;
        Assert(line.isHistoryEventMessage, @"PART is an event message");

        line.lineType = LINE_TYPE_QUIT;
        Assert(line.isHistoryEventMessage, @"QUIT is an event message");

        line.lineType = LINE_TYPE_SYSTEM;
        line.body = @"You have joined the channel";
        Assert(line.isHistoryEventMessage, @"own JOIN system line is an event message");

        line.body = @"You have left the channel";
        Assert(line.isHistoryEventMessage, @"own PART system line is an event message");

        line.body = @"Disconnected";
        Assert(line.isHistoryEventMessage, @"disconnect system line is an event message");

        line.lineType = LINE_TYPE_PRIVMSG;
        line.body = @"Disconnected";
        Assert(!line.isHistoryEventMessage, @"message text must not be filtered");

        line.lineType = LINE_TYPE_TOPIC;
        line.body = @"Topic changed";
        Assert(!line.isHistoryEventMessage, @"topic lines remain in history");

        line.lineType = LINE_TYPE_REPLY;
        line.body = @"Mode: +nrt";
        Assert(line.isHistoryEventMessage, @"initial channel mode reply is an event message");

        line.lineType = LINE_TYPE_MODE;
        line.body = @"Someone has changed mode: +o Nick";
        Assert(!line.isHistoryEventMessage, @"live mode changes remain in history");

        NSLog(@"LogLine tests passed");
    }
    return 0;
}
