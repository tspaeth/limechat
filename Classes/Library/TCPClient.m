// LimeChat is copyrighted free software by Satoshi Nakagawa <psychs AT limechat DOT net>.
// You can redistribute it and/or modify it under the terms of the GPL version 2 (see the file GPL.txt).

#import "TCPClient.h"
#import <Network/Network.h>
#import <Security/SecProtocolOptions.h>
#import <SystemConfiguration/SystemConfiguration.h>


#define LF  0xa
#define CR  0xd


@implementation TCPClient
{
    nw_connection_t _modernConnection;
    NSMutableData* _buffer;
    int _tag;
}

- (id)init
{
    self = [super init];
    if (self) {
        _buffer = [NSMutableData new];
    }
    return self;
}

- (id)initWithAcceptedConnection:(nw_connection_t)connection
{
    self = [self init];
    if (self) {
        _active = _connecting = YES;
        _sendQueueSize = 0;
        [self startModernConnection:connection];
    }
    return self;
}

- (void)dealloc
{
    if (_modernConnection) {
        nw_connection_cancel(_modernConnection);
    }
}

- (void)open
{
    [self close];

    [_buffer setLength:0];
    ++_tag;

    _active = _connecting = YES;
    _sendQueueSize = 0;

    BOOL usesProxy = _useSystemSocks || _useSocks;
    if (usesProxy && (!_useSystemSocks && _socksVersion == 4)) {
        [self failToOpenWithMessage:
            @"SOCKS4 is no longer supported. Please configure a SOCKS5 proxy."];
        return;
    }
    if (usesProxy) {
        if (@available(macOS 14.0, *)) {
            // Network.framework provides native SOCKS5 proxy support.
        }
        else {
            [self failToOpenWithMessage:
                @"SOCKS5 proxies require macOS 14 or later in this version of LimeChat."];
            return;
        }
    }

    [self openModernConnection];
}

- (void)close
{
    if (!_modernConnection) return;

    ++_tag;

    if (_modernConnection) {
        nw_connection_cancel(_modernConnection);
        _modernConnection = nil;
    }

    _active = _connecting = NO;
    _sendQueueSize = 0;
}

- (NSData*)read
{
    NSData* result = _buffer;
    _buffer = [NSMutableData new];
    return result;
}

- (NSData*)readLine
{
    NSUInteger len = [_buffer length];
    if (!len) return nil;

    const char* bytes = [_buffer bytes];
    char* p = memchr(bytes, LF, len);
    if (!p) return nil;
    NSUInteger n = (NSUInteger)(p - bytes);

    if (n > 0) {
        char prev = *(p - 1);
        if (prev == CR) {
            --n;
        }
    }

    NSMutableData* result = _buffer;

    ++p;
    if (p < bytes + len) {
        _buffer = [[NSMutableData alloc] initWithBytes:p length:bytes + len - p];
    }
    else {
        _buffer = [NSMutableData new];
    }

    [result setLength:n];
    return result;
}

- (void)write:(NSData*)data
{
    if (![self connected]) return;

    ++_sendQueueSize;

    if (_modernConnection) {
        int tag = _tag;
        nw_connection_t connection = _modernConnection;
        dispatch_data_t content =
            dispatch_data_create(data.bytes, data.length, dispatch_get_main_queue(), ^{
                (void)data;
            });
        nw_connection_send(connection, content, NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT, true,
                           ^(nw_error_t error) {
            if (tag != self->_tag || connection != self->_modernConnection) return;
            if (error) {
                [self modernConnection:connection failedWithError:error tag:tag];
                return;
            }
            if (self->_sendQueueSize > 0) --self->_sendQueueSize;
            if ([self.delegate respondsToSelector:@selector(tcpClientDidSendData:)]) {
                [self.delegate tcpClientDidSendData:self];
            }
        });
        return;
    }

}

- (BOOL)connected
{
    if (_modernConnection) {
        return _active && !_connecting;
    }
    return NO;
}

- (void)openModernConnection
{
    nw_parameters_t parameters = nil;
    if (_useSSL) {
        BOOL validatesCertificateChain = _useSSLCertificateVerification;
        parameters = nw_parameters_create_secure_tcp(^(nw_protocol_options_t options) {
            sec_protocol_options_t securityOptions = nw_tls_copy_sec_protocol_options(options);
            sec_protocol_options_set_min_tls_protocol_version(securityOptions,
                                                               tls_protocol_version_TLSv12);
            if (!validatesCertificateChain) {
                sec_protocol_options_set_verify_block(securityOptions,
                    ^(sec_protocol_metadata_t metadata, sec_trust_t trust,
                      sec_protocol_verify_complete_t complete) {
                        complete(true);
                    }, dispatch_get_main_queue());
            }
        }, NW_PARAMETERS_DEFAULT_CONFIGURATION);
    }
    else {
        parameters = nw_parameters_create_secure_tcp(NW_PARAMETERS_DISABLE_PROTOCOL,
                                                       NW_PARAMETERS_DEFAULT_CONFIGURATION);
    }

    if (@available(macOS 14.0, *)) {
        if ((_useSystemSocks || (_useSocks && _socksVersion == 5)) &&
            ![self configureModernSocksForParameters:parameters]) {
            _active = _connecting = NO;
            if ([_delegate respondsToSelector:@selector(tcpClient:error:)]) {
                [_delegate tcpClient:self error:@"The SOCKS proxy configuration is incomplete."];
            }
            if ([_delegate respondsToSelector:@selector(tcpClientDidDisconnect:)]) {
                [_delegate tcpClientDidDisconnect:self];
            }
            return;
        }
    }

    NSString* service = [NSString stringWithFormat:@"%d", _port];
    nw_endpoint_t endpoint = nw_endpoint_create_host(_host.UTF8String, service.UTF8String);
    nw_connection_t connection = nw_connection_create(endpoint, parameters);
    [self startModernConnection:connection];
}

- (void)startModernConnection:(nw_connection_t)connection
{
    _modernConnection = connection;
    int tag = _tag;

    nw_connection_set_queue(connection, dispatch_get_main_queue());
    nw_connection_set_state_changed_handler(connection,
        ^(nw_connection_state_t state, nw_error_t error) {
            if (tag != self->_tag || connection != self->_modernConnection) return;

            if (state == nw_connection_state_ready) {
                self->_connecting = NO;
                if ([self.delegate respondsToSelector:@selector(tcpClientDidConnect:)]) {
                    [self.delegate tcpClientDidConnect:self];
                }
                [self receiveFromModernConnection:connection tag:tag];
            }
            else if (state == nw_connection_state_failed) {
                [self modernConnection:connection failedWithError:error tag:tag];
            }
        });
    nw_connection_start(connection);
}

- (BOOL)configureModernSocksForParameters:(nw_parameters_t)parameters API_AVAILABLE(macos(14.0))
{
    NSString* host = _proxyHost;
    int port = _proxyPort;
    NSString* user = _proxyUser;
    NSString* password = _proxyPassword;

    if (_useSystemSocks) {
        NSDictionary* proxies = CFBridgingRelease(SCDynamicStoreCopyProxies(NULL));
        host = [proxies objectForKey:(NSString*)kSCPropNetProxiesSOCKSProxy];
        port = [[proxies objectForKey:(NSString*)kSCPropNetProxiesSOCKSPort] intValue];
        if (@available(macOS 15.0, *)) {
            user = [proxies objectForKey:(NSString*)kSCPropNetProxiesSOCKSUser];
        }
        password = nil;
    }

    if (!host.length || port < 1 || port > UINT16_MAX) return NO;

    NSString* service = [NSString stringWithFormat:@"%d", port];
    nw_endpoint_t endpoint = nw_endpoint_create_host(host.UTF8String, service.UTF8String);
    nw_proxy_config_t proxy = nw_proxy_config_create_socksv5(endpoint);
    if (user.length) {
        nw_proxy_config_set_username_and_password(proxy, user.UTF8String,
                                                   password.length ? password.UTF8String : NULL);
    }
    nw_proxy_config_set_failover_allowed(proxy, false);

    NSString* contextName = [NSString stringWithFormat:@"net.limechat.socks.%@",
                             [NSUUID UUID].UUIDString];
    nw_privacy_context_t context = nw_privacy_context_create(contextName.UTF8String);
    nw_privacy_context_add_proxy(context, proxy);
    nw_parameters_set_privacy_context(parameters, context);
    return YES;
}

- (void)receiveFromModernConnection:(nw_connection_t)connection tag:(int)tag
{
    nw_connection_receive(connection, 1, 64 * 1024,
        ^(dispatch_data_t content, nw_content_context_t context, bool isComplete, nw_error_t error) {
            if (tag != self->_tag || connection != self->_modernConnection) return;

            if (content) {
                dispatch_data_apply(content,
                    ^bool(dispatch_data_t region, size_t offset, const void* buffer, size_t size) {
                        [self->_buffer appendBytes:buffer length:size];
                        return true;
                    });
                if ([self.delegate respondsToSelector:@selector(tcpClientDidReceiveData:)]) {
                    [self.delegate tcpClientDidReceiveData:self];
                }

                // The delegate has consumed every complete line by now, so what is left
                // has no line ending yet. Do not let a peer grow it without bound.
                if (tag == self->_tag && connection == self->_modernConnection
                    && self->_maxBufferedLength && self->_buffer.length > self->_maxBufferedLength) {
                    [self modernConnectionExceededBufferLimit:connection tag:tag];
                    return;
                }
            }

            if (error) {
                [self modernConnection:connection failedWithError:error tag:tag];
            }
            else if (isComplete) {
                [self modernConnectionDidDisconnect:connection tag:tag];
            }
            else {
                [self receiveFromModernConnection:connection tag:tag];
            }
        });
}

- (void)modernConnection:(nw_connection_t)connection failedWithError:(nw_error_t)error tag:(int)tag
{
    if (tag != _tag || connection != _modernConnection) return;

    NSError* connectionError = error ? CFBridgingRelease(nw_error_copy_cf_error(error)) : nil;
    NSString* message = connectionError.localizedDescription ?: @"The connection failed.";
    if ([_delegate respondsToSelector:@selector(tcpClient:error:)]) {
        [_delegate tcpClient:self error:message];
    }
    [self modernConnectionDidDisconnect:connection tag:tag];
}

- (void)modernConnectionExceededBufferLimit:(nw_connection_t)connection tag:(int)tag
{
    if (tag != _tag || connection != _modernConnection) return;

    [_buffer setLength:0];
    if ([_delegate respondsToSelector:@selector(tcpClient:error:)]) {
        [_delegate tcpClient:self error:@"The server sent more data than allowed without ending the line."];
    }
    [self modernConnectionDidDisconnect:connection tag:tag];
}

- (void)modernConnectionDidDisconnect:(nw_connection_t)connection tag:(int)tag
{
    if (tag != _tag || connection != _modernConnection) return;

    _modernConnection = nil;
    _active = _connecting = NO;
    _sendQueueSize = 0;
    nw_connection_cancel(connection);
    if ([_delegate respondsToSelector:@selector(tcpClientDidDisconnect:)]) {
        [_delegate tcpClientDidDisconnect:self];
    }
}

- (void)failToOpenWithMessage:(NSString*)message
{
    _active = _connecting = NO;
    _sendQueueSize = 0;
    if ([_delegate respondsToSelector:@selector(tcpClient:error:)]) {
        [_delegate tcpClient:self error:message];
    }
    if ([_delegate respondsToSelector:@selector(tcpClientDidDisconnect:)]) {
        [_delegate tcpClientDidDisconnect:self];
    }
}

@end
