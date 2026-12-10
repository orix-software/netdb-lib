;struct hostent  *gethostbyname(const char *name);

.include "telestrat.inc"

.export _gethostbyname
.export _h_errno
.export _netdb_dns_server
.export _netdb_dns_used

.import gethostbyname
.import dns1
.import netdb_dns_used
.import netdb_h_name
.import netdb_h_addr

AF_INET_C = 2 ; AF_INET in socket.h

_netdb_dns_server := dns1
_netdb_dns_used   := netdb_dns_used

.proc _gethostbyname
    ;;@brief Get host information by name (IPv4). DNS server : netdb_dns_server if not 0.0.0.0, else the DNS of the kernel (DHCP), else 8.8.8.8
    ;;@proto struct hostent *gethostbyname(const char *name);
    ;;@param name The host name (null terminated)
    ;;@returns A ptr to a static struct hostent, or NULL if an error occurred (h_errno contains the error)
    ;;@note h_name is the name of the A record (canonical name), h_addr_list[0] points to the 4 bytes of the IP (network order). The struct is overwritten by the next call.

    jsr     gethostbyname
    cmp     #$00
    bne     found

    ; Error : X = error code
    stx     _h_errno
    ldx     #$00
    rts

found:
    lda     #$00
    sta     _h_errno

    lda     #<hostent
    ldx     #>hostent
    rts
.endproc

_h_errno:
    .byte $00

hostent:
    .addr   netdb_h_name   ; h_name
    .addr   aliases        ; h_aliases
    .word   AF_INET_C      ; h_addrtype
    .word   4              ; h_length
    .addr   addr_list      ; h_addr_list

aliases:
    .addr   $0000          ; No alias

addr_list:
    .addr   netdb_h_addr
    .addr   $0000
