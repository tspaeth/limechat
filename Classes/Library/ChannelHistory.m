// LimeChat is copyrighted free software by Satoshi Nakagawa <psychs AT limechat DOT net>.
// You can redistribute it and/or modify it under the terms of the GPL version 2 (see the file GPL.txt).

#import "ChannelHistory.h"
#import "IRCClient.h"
#import "IRCChannel.h"
#import "LogLine.h"
#import "NSStringHelper.h"


static NSString* const ChannelHistoryLinesKey = @"lines";
static const NSUInteger ChannelHistoryFormatVersion = 1;
static NSHashTable* ChannelHistoryInstances;


static NSString* ChannelHistoryBasePath(void)
{
    NSString* applicationSupportPath = NSHomeDirectory();
    NSArray* urls = [[NSFileManager defaultManager] URLsForDirectory:NSApplicationSupportDirectory
                                                            inDomains:NSUserDomainMask];
    if (urls.count) {
        applicationSupportPath = [[urls objectAtIndex:0] path];
    }

#ifdef TARGET_APP_STORE
    applicationSupportPath = [applicationSupportPath stringByAppendingPathComponent:[[NSBundle mainBundle] bundleIdentifier]];
#else
    applicationSupportPath = [applicationSupportPath stringByAppendingPathComponent:@"LimeChat"];
#endif

    return [applicationSupportPath stringByAppendingPathComponent:@"History"];
}


@implementation ChannelHistory
{
    NSString* _filePath;
    NSMutableArray* _entries;
    BOOL _loaded;
    BOOL _writeScheduled;
}

+ (void)initialize
{
    if (self == [ChannelHistory class]) {
        ChannelHistoryInstances = [NSHashTable weakObjectsHashTable];
    }
}

+ (BOOL)clearAllHistory:(NSError**)error
{
    for (ChannelHistory* history in ChannelHistoryInstances.allObjects) {
        [history clear];
    }

    NSString* path = ChannelHistoryBasePath();
    NSFileManager* fileManager = [NSFileManager defaultManager];
    if (![fileManager fileExistsAtPath:path]) return YES;
    return [fileManager removeItemAtPath:path error:error];
}

- (id)initWithClient:(IRCClient*)client channel:(IRCChannel*)channel
{
    self = [super init];
    if (self) {
        NSString* networkName = client.config.name.length ? client.config.name : client.config.host;
        networkName = networkName.length ? networkName : @"Network";
        NSString* networkDirectory = [NSString stringWithFormat:@"%d-%@",
                                      client.config.uid,
                                      [networkName safeFileName]];

        NSString* historyDirectory = [ChannelHistoryBasePath() stringByAppendingPathComponent:networkDirectory];
        NSString* channelFile = [NSString stringWithFormat:@"%@.json", [channel.name safeFileName]];
        _filePath = [historyDirectory stringByAppendingPathComponent:channelFile];
        [ChannelHistoryInstances addObject:self];
    }
    return self;
}

- (void)dealloc
{
    [self flush];
    [ChannelHistoryInstances removeObject:self];
}

- (void)loadEntries
{
    if (_loaded) return;
    _loaded = YES;
    _entries = [NSMutableArray array];

    NSData* data = [NSData dataWithContentsOfFile:_filePath];
    if (!data.length) return;

    NSDictionary* root = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![root isKindOfClass:[NSDictionary class]]) return;

    NSArray* lines = [root objectForKey:ChannelHistoryLinesKey];
    if (![lines isKindOfClass:[NSArray class]]) return;

    for (id entry in lines) {
        if ([entry isKindOfClass:[NSDictionary class]]) {
            [_entries addObject:entry];
        }
    }
}

- (NSArray*)loadLinesWithLimit:(NSUInteger)limit
{
    [self loadEntries];
    [self trimToLimit:limit];

    NSMutableArray* result = [NSMutableArray arrayWithCapacity:_entries.count];
    for (NSDictionary* entry in _entries) {
        LogLine* line = [self lineFromDictionary:entry];
        if (line) {
            [result addObject:line];
        }
    }
    return result;
}

- (void)appendLine:(LogLine*)line limit:(NSUInteger)limit
{
    if (!line || !line.body) return;

    [self loadEntries];
    [_entries addObject:[self dictionaryFromLine:line]];
    [self trimToLimit:limit];
    [self scheduleWrite];
}

- (void)trimToLimit:(NSUInteger)limit
{
    if (limit < 1) limit = 1;
    if (_entries.count <= limit) return;

    NSRange excess = NSMakeRange(0, _entries.count - limit);
    [_entries removeObjectsInRange:excess];
}

- (NSDictionary*)dictionaryFromLine:(LogLine*)line
{
    NSMutableDictionary* result = [NSMutableDictionary dictionary];
    if (line.time) [result setObject:line.time forKey:@"time"];
    if (line.place) [result setObject:line.place forKey:@"place"];
    if (line.nick) [result setObject:line.nick forKey:@"nick"];
    if (line.body) [result setObject:line.body forKey:@"body"];
    if (line.nickInfo) [result setObject:line.nickInfo forKey:@"nickInfo"];
    if (line.clickInfo) [result setObject:line.clickInfo forKey:@"clickInfo"];
    [result setObject:@(line.lineType) forKey:@"lineType"];
    [result setObject:@(line.memberType) forKey:@"memberType"];
    [result setObject:@(line.identified) forKey:@"identified"];
    [result setObject:@(line.nickColorNumber) forKey:@"nickColorNumber"];
    return result;
}

- (LogLine*)lineFromDictionary:(NSDictionary*)entry
{
    NSString* body = [entry objectForKey:@"body"];
    if (![body isKindOfClass:[NSString class]]) return nil;

    LogLine* line = [LogLine new];
    id value = nil;

    value = [entry objectForKey:@"time"];
    if ([value isKindOfClass:[NSString class]]) line.time = value;
    value = [entry objectForKey:@"place"];
    if ([value isKindOfClass:[NSString class]]) line.place = value;
    value = [entry objectForKey:@"nick"];
    if ([value isKindOfClass:[NSString class]]) line.nick = value;
    line.body = body;
    value = [entry objectForKey:@"nickInfo"];
    if ([value isKindOfClass:[NSString class]]) line.nickInfo = value;
    value = [entry objectForKey:@"clickInfo"];
    if ([value isKindOfClass:[NSString class]]) line.clickInfo = value;

    line.lineType = [[entry objectForKey:@"lineType"] intValue];
    line.memberType = [[entry objectForKey:@"memberType"] intValue];
    line.identified = [[entry objectForKey:@"identified"] boolValue];
    line.nickColorNumber = [[entry objectForKey:@"nickColorNumber"] intValue];

    // Restored lines must never create a fresh highlight or notification.
    line.keywords = nil;
    line.excludeWords = nil;
    return line;
}

- (void)scheduleWrite
{
    if (_writeScheduled) return;
    _writeScheduled = YES;
    [self performSelector:@selector(write) withObject:nil afterDelay:0.5];
}

- (void)flush
{
    if (!_writeScheduled) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(write) object:nil];
    [self write];
}

- (void)clear
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(write) object:nil];
    _writeScheduled = NO;
    _loaded = YES;
    _entries = [NSMutableArray array];
}

- (void)write
{
    _writeScheduled = NO;
    if (!_loaded) return;

    NSDictionary* root = @{
        @"version": @(ChannelHistoryFormatVersion),
        ChannelHistoryLinesKey: _entries,
    };
    NSData* data = [NSJSONSerialization dataWithJSONObject:root options:0 error:nil];
    if (!data) return;

    NSString* directory = [_filePath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory
                             withIntermediateDirectories:YES
                                              attributes:@{ NSFilePosixPermissions: @0700 }
                                                   error:nil];
    if ([data writeToFile:_filePath options:NSDataWritingAtomic error:nil]) {
        // Chat history is private to the user.
        [[NSFileManager defaultManager] setAttributes:@{ NSFilePosixPermissions: @0600 }
                                         ofItemAtPath:_filePath
                                                error:nil];
    }
}

@end
