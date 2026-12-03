// ==============================================================================
// ⚡️ M5 CLUSTER AUTO-DISCOVERY ENGINE (m5_cluster_discovery.mm)
// ==============================================================================
// Apple Bonjour (mDNS) peer discovery and automatic node pairing.
// ==============================================================================

#import "m5_cluster_discovery.h"
#import "m5_cluster_coordinator.h"
#import <Foundation/Foundation.h>
#include <arpa/inet.h>
#include <vector>
#include <mutex>
#include <string>

@interface M5ClusterDiscoveryManager : NSObject <NSNetServiceDelegate, NSNetServiceBrowserDelegate>
@property (nonatomic, strong) NSNetService *publishedService;
@property (nonatomic, strong) NSNetServiceBrowser *browser;
@property (nonatomic, strong) NSMutableArray<NSNetService *> *discoveredServices;
- (void)startWithPort:(uint16_t)port socName:(NSString *)soc ramGb:(uint32_t)ram;
- (void)stop;
@end

static M5ClusterDiscoveryManager *s_discoveryManager = nil;
static std::vector<m5_peer_node_t> s_peers;
static std::mutex s_peers_mutex;

@implementation M5ClusterDiscoveryManager

- (instancetype)init {
    self = [super init];
    if (self) {
        _discoveredServices = [NSMutableArray array];
    }
    return self;
}

- (void)startWithPort:(uint16_t)port socName:(NSString *)soc ramGb:(uint32_t)ram {
    [self stop];

    NSString *hostName = [[NSHost currentHost] localizedName];
    if (!hostName || hostName.length == 0) {
        hostName = @"Apple Silicon Node";
    }

    // 1. Publish Local Node Advertisement
    self.publishedService = [[NSNetService alloc] initWithDomain:@"local."
                                                            type:@"_m5cluster._tcp."
                                                            name:hostName
                                                            port:port];
    [self.publishedService setDelegate:self];

    NSDictionary *txtDict = @{
        @"soc": soc ?: @"Apple Silicon",
        @"ram": [NSString stringWithFormat:@"%u", ram],
        @"free_ram": [NSString stringWithFormat:@"%u", ram > 8 ? ram - 6 : ram / 2],
        @"ver": @"5.0.0"
    };

    NSMutableDictionary *dataDict = [NSMutableDictionary dictionary];
    for (NSString *key in txtDict) {
        dataDict[key] = [txtDict[key] dataUsingEncoding:NSUTF8StringEncoding];
    }
    [self.publishedService setTXTRecordData:[NSNetService dataFromTXTRecordDictionary:dataDict]];
    [self.publishedService publish];

    // 2. Start Browsing for Other Macs on the Network
    self.browser = [[NSNetServiceBrowser alloc] init];
    [self.browser setDelegate:self];
    [self.browser searchForServicesOfType:@"_m5cluster._tcp." inDomain:@"local."];
}

- (void)stop {
    if (self.publishedService) {
        [self.publishedService stop];
        self.publishedService = nil;
    }
    if (self.browser) {
        [self.browser stop];
        self.browser = nil;
    }
    [self.discoveredServices removeAllObjects];

    std::lock_guard<std::mutex> lock(s_peers_mutex);
    s_peers.clear();
}

#pragma mark - NSNetServiceBrowserDelegate

- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didFindService:(NSNetService *)service moreComing:(BOOL)moreComing {
    // Ignore self advertisement
    if ([service.name isEqualToString:self.publishedService.name]) {
        return;
    }

    [self.discoveredServices addObject:service];
    [service setDelegate:self];
    [service resolveWithTimeout:5.0];
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didRemoveService:(NSNetService *)service moreComing:(BOOL)moreComing {
    [self.discoveredServices removeObject:service];

    std::lock_guard<std::mutex> lock(s_peers_mutex);
    std::string removedName = [service.name UTF8String];
    s_peers.erase(std::remove_if(s_peers.begin(), s_peers.end(),
        [&](const m5_peer_node_t &p) { return std::string(p.name) == removedName; }), s_peers.end());

    m5::ClusterCoordinator::instance().remove_node(removedName);
}

#pragma mark - NSNetServiceDelegate

- (void)netServiceDidResolveAddress:(NSNetService *)service {
    char ipStr[INET6_ADDRSTRLEN] = {0};
    uint16_t resolvedPort = (uint16_t)service.port;
    bool isThunderbolt = false;

    for (NSData *addressData in service.addresses) {
        struct sockaddr *sa = (struct sockaddr *)[addressData bytes];
        if (sa->sa_family == AF_INET) {
            struct sockaddr_in *sin = (struct sockaddr_in *)sa;
            inet_ntop(AF_INET, &(sin->sin_addr), ipStr, sizeof(ipStr));
            std::string ip = ipStr;
            // Thunderbolt bridges typically use 169.254.x.x or direct subnet
            if (ip.find("169.254.") == 0 || ip.find("192.168.2.") == 0) {
                isThunderbolt = true;
                break;
            }
        }
    }

    // Parse TXT Record
    NSData *txtData = [service TXTRecordData];
    NSDictionary *txtDict = txtData ? [NSNetService dictionaryFromTXTRecordData:txtData] : nil;

    NSString *socStr = @"Apple Silicon Node";
    uint32_t ram = 36;
    uint32_t freeRam = 28;

    if (txtDict) {
        if (NSData *d = txtDict[@"soc"]) {
            socStr = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: socStr;
        }
        if (NSData *d = txtDict[@"ram"]) {
            NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
            if (s) ram = (uint32_t)[s intValue];
        }
        if (NSData *d = txtDict[@"free_ram"]) {
            NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
            if (s) freeRam = (uint32_t)[s intValue];
        }
    }

    m5_peer_node_t peer;
    memset(&peer, 0, sizeof(peer));
    snprintf(peer.name, sizeof(peer.name), "%s", [service.name UTF8String]);
    snprintf(peer.ip, sizeof(peer.ip), "%s", ipStr[0] ? ipStr : "127.0.0.1");
    peer.port = resolvedPort;
    snprintf(peer.soc_name, sizeof(peer.soc_name), "%s", [socStr UTF8String]);
    peer.total_ram_gb = ram;
    peer.free_ram_gb = freeRam;
    peer.bandwidth_gbps = isThunderbolt ? 80.0 : 10.0;
    peer.is_thunderbolt = isThunderbolt;

    {
        std::lock_guard<std::mutex> lock(s_peers_mutex);
        // Replace existing or append
        bool found = false;
        for (auto &p : s_peers) {
            if (std::string(p.name) == peer.name) {
                p = peer;
                found = true;
                break;
            }
        }
        if (!found) {
            s_peers.push_back(peer);
        }
    }

    // Register with cluster coordinator
    m5::ClusterNode cNode;
    cNode.node_id = peer.name;
    cNode.hostname = peer.name;
    cNode.ip_address = peer.ip;
    cNode.port = peer.port;
    cNode.soc_name = peer.soc_name;
    cNode.total_ram_gb = peer.total_ram_gb;
    cNode.free_ram_gb = peer.free_ram_gb;
    cNode.link_bandwidth_gbps = peer.bandwidth_gbps;
    cNode.is_primary = false;
    cNode.is_active = true;
    m5::ClusterCoordinator::instance().add_remote_node(cNode);
}

@end

// C-ABI Implementations
extern "C" {

int m5_cluster_discovery_start(uint16_t port, const char* soc_name, uint32_t ram_gb) {
    if (!s_discoveryManager) {
        s_discoveryManager = [[M5ClusterDiscoveryManager alloc] init];
    }
    NSString *soc = soc_name ? [NSString stringWithUTF8String:soc_name] : @"Apple M5 Pro";
    [s_discoveryManager startWithPort:port socName:soc ramGb:ram_gb];
    return 0;
}

void m5_cluster_discovery_stop(void) {
    if (s_discoveryManager) {
        [s_discoveryManager stop];
    }
}

int m5_cluster_discovery_get_peer_count(void) {
    std::lock_guard<std::mutex> lock(s_peers_mutex);
    return (int)s_peers.size();
}

int m5_cluster_discovery_get_peer(int index, m5_peer_node_t* out_peer) {
    if (!out_peer) return -1;
    std::lock_guard<std::mutex> lock(s_peers_mutex);
    if (index < 0 || index >= (int)s_peers.size()) return -2;
    *out_peer = s_peers[index];
    return 0;
}

}
