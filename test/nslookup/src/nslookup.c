#include <stdio.h>
#include <stdlib.h>
#include <arpa/inet.h>
#include "inetextend.h"
#include "../../../src/include/netdb.h"

/* Usage : nslookup [hostname [dns_server]]
   Without dns_server, gethostbyname uses the DNS given by the DHCP (kernel) */

static void lookup(const char *hostname) {
    struct hostent *host;
    unsigned char *ip;

    printf("Resolving %s\n", hostname);

    host = gethostbyname(hostname);

    printf("DNS    : %d.%d.%d.%d\n", netdb_dns_used[0], netdb_dns_used[1], netdb_dns_used[2], netdb_dns_used[3]);

    if (host == NULL) {
        printf("gethostbyname error : %d\n", h_errno);
        return;
    }

    ip = (unsigned char *)host->h_addr_list[0];
    printf("Name   : %s\n", host->h_name);
    printf("IPv4   : %d.%d.%d.%d\n", ip[0], ip[1], ip[2], ip[3]);
}

int main(int argc, char *argv[]) {
    /* Useless instruction : workaround for kernel bug when relocbin truncates the reloc table */
    __asm__("nop");

    if (argc == 3) {
        if (inet_aton(argv[2], (unsigned long *)netdb_dns_server) == 0) {
            printf("Invalid DNS server ip\n");
            return 1;
        }
    }

    if (argc >= 2) {
        lookup(argv[1]);
        return 0;
    }

    /* CNAME chain : the answer uses DNS compression */
    lookup("www.tf1.fr");
    lookup("www.oric.org");
    /* NXDOMAIN */
    lookup("nothing.invalid");
    return 0;
}
