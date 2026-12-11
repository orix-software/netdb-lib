.include "telestrat.inc"
.include "SDK_memory.mac"

; ch395.inc is only needed by socket.inc (SOCK_* = CH395_PROTO_TYPE_* constants)
.include "ch395.inc"
.include "socket.inc"
.include "socket.mac"

.include "netdb.inc"

.macpack longbranch

DNS_HEADER_LENGTH   = 12
DNS_MAX_NAME_LENGTH = 42   ; query2 can hold a QNAME of 42 + 2 bytes
DNS_BUFFER_SIZE     = 512  ; Receive buffer (malloc) : max size of a DNS answer over UDP
DNS_TYPE_A          = 1
DNS_CLASS_IN        = 1
DNS_RCODE_SERVFAIL  = 2
DNS_RCODE_NXDOMAIN  = 3
DNS_PORT            = 53
DNS_MAX_JUMPS       = 16   ; Max compression pointers followed while decoding a name
NETDB_H_NAME_SIZE   = 64   ; 63 chars + 0
RECV_OK             = 0    ; EOK returned in A by RECV

; Kernel call KERNEL_GET_NETWORK_INFO (XBANK, see kernel src/include/network.inc)
; Returns in A/Y a buffer (XMALLOC, to free with XFREE) : ip (4), gateway (4), netmask (4), dns1 (4), dns2 (4)
KERNEL_GET_NETWORK_INFO   = $0D
KERNEL_NETWORK_INFO_OK    = $00
NETWORK_INFO_DNS1         = 12 ; Offset of DNS 1 in the buffer
NETWORK_INFO_DNS2         = 16 ; Offset of DNS 2 in the buffer

.export gethostbyname
.export dns1
.export netdb_dns_used
.export netdb_h_name
.export netdb_h_addr

; Zero page used while parsing the answer (no kernel call is done during parsing)
dns_ptr  := RES  ; Current position in the received packet
dns_end  := RESB ; First byte after the received packet
name_ptr := TR2  ; Read position while decoding a name (TR2 and TR3)

.proc gethostbyname
    ;;@brief Resolve a host name into an IPv4 address with a DNS query (UDP, port 53), with the kernel sockets (socket.mac).
    ;;@inputA Low byte of the ptr to the name to resolve (null terminated string)
    ;;@inputX High byte of the ptr to the name to resolve
    ;;@modifyMEM_RES
    ;;@modifyMEM_RESB
    ;;@modifyMEM_TR0
    ;;@modifyMEM_TR1
    ;;@modifyMEM_TR2
    ;;@modifyMEM_TR3
    ;;@modifyMEM_TR4
    ;;@returnsA First byte of the IP, or 0 if an error occurred
    ;;@returnsY Second byte of the IP
    ;;@returnsX Third byte of the IP, or the error code if A = 0
    ;;@returnsMEM_TR0 Third byte of the IP
    ;;@returnsMEM_TR1 Fourth byte of the IP
    ;;@note The 4 bytes of the IP are also in netdb_h_addr (network order). netdb_h_name contains the name of the A record (canonical name, after the CNAME), decoded with the DNS name compression (RFC 1035 4.1.4).
    ;;@note DNS server : dns1 (4 bytes, network order) if a program wrote an IP there, else the DNS 1 (or DNS 2) given by the DHCP, read in the kernel (KERNEL_GET_NETWORK_INFO), else 8.8.8.8. The server used is in netdb_dns_used.
    ;;@note The network must be started (netchk) before the call.
    ;;@failure A = 0 and X contains NETDB_xxx (netdb.inc) or a socket error (socket.inc)

    sta     RES
    stx     RES + 1

    ; Check the length of the name
    ldy     #$00

strlen:
    lda     (RES),y
    beq     check_empty_name
    iny
    cpy     #DNS_MAX_NAME_LENGTH + 1
    bne     strlen

name_error:
    ldx     #NETDB_NO_RECOVERY
    lda     #$00
    rts

check_empty_name:
    cpy     #$00
    beq     name_error

    ; Build QNAME into query2 : "www.oric.org" -> 3,"www",4,"oric",3,"org",0
    lda     #<query2
    sta     RESB

    lda     #>query2
    sta     RESB + 1

    ; Header + first length byte + end of QNAME, QTYPE, QCLASS
    lda     #DNS_HEADER_LENGTH + 1 + 5
    sta     query_length

    lda     #$00
    sta     query_length + 1

restart_parse:
    ldy     #$00

parse_host:
    lda     (RES),y ; Get char
    beq     out_first ; If it's 0, then we are done
    cmp     #'.'
    beq     inc_res
    iny
    sta     (RESB),y
    inc     query_length ; Inc for char
    jmp     parse_host

inc_res:
    ; Empty label ("..", ".oric.org") is not allowed
    cpy     #$00
    beq     name_error

    tya     ; Store length of the label
    ldy     #$00
    sta     (RESB),y

    tay
    iny
    tya

    pha

    clc
    adc     RES
    bcc     do_not_inc
    inc     RES + 1

do_not_inc:
    sta     RES

    pla
    clc
    adc     RESB
    bcc     do_not_inc_RESB
    inc     RESB + 1

do_not_inc_RESB:
    sta     RESB

    inc     query_length ; Inc for length value
    jmp     restart_parse

out_first:
    ; Empty last label ("oric.org.") is not allowed
    cpy     #$00
    beq     name_error

    ; Store the length of the last label
    tya
    ldy     #$00
    sta     (RESB),y
    tay

    iny
    lda     #$00 ; End of QNAME
    sta     (RESB),y

    iny
    sta     (RESB),y ; QTYPE = A

    iny
    lda     #DNS_TYPE_A
    sta     (RESB),y

    iny
    lda     #$00 ; QCLASS = IN
    sta     (RESB),y

    iny
    lda     #DNS_CLASS_IN
    sta     (RESB),y

    ; New ID for each query
    inc     header2 + 1

    ; Allocate the receive buffer before opening the socket
    malloc  #DNS_BUFFER_SIZE, buffer_ptr
    cpy     #$00
    bne     create_socket
    cmp     #$00
    bne     create_socket

    ldx     #NETDB_NO_MEMORY
    lda     #$00
    rts

create_socket:
    ; Choose the DNS server (dns1, kernel or 8.8.8.8) into netdb_dns_used
    jsr     dns_select_server

    ; UDP socket. A = socket id, or INVALID_SOCKET (network not started, no free socket)
    SOCKET  #AF_INET, #SOCK_DGRAM, #$00
    sta     current_socket
    cmp     #INVALID_SOCKET
    bne     connect_socket

    ; The socket is not opened, only free the buffer
    ldx     #ENETDOWN
    jmp     free_buffer_and_return_error

connect_socket:
    ; UDP : connect only sets the destination IP and port (the kernel sets the source port)
    ; dns_server_ptr = ptr to the 4 bytes of the IP (netdb_dns_used), dns_port = port (high byte first)
    CONNECT current_socket, dns_server_ptr, dns_port
    cmp     #$00
    beq     send_query

    ldx     #EHOSTUNREACH
    jmp     close_socket_and_return_error

send_query:
    ; query_ptr = ptr to the query (header2 + query2). A = 0 if the query is sent
    SEND    current_socket, query_ptr, query_length
    cmp     #$00
    beq     receive_answer

    ldx     #ENETDOWN
    jmp     close_socket_and_return_error

receive_answer:
    ; Max length to receive : the kernel (krecv) reads it in TR3/TR4, RECV does not set it
    lda     #<DNS_BUFFER_SIZE
    sta     TR3
    lda     #>DNS_BUFFER_SIZE
    sta     TR4

    ; A = EOK if something had been received, Y = low length, X = high length
    RECV    current_socket, buffer_ptr
    cmp     #RECV_OK
    beq     store_length

    ldx     #ETIMEDOUT
    jmp     close_socket_and_return_error

store_length:
    sty     length_received
    stx     length_received + 1

    CLOSE_SOCKET current_socket

    ; Never parse more than the buffer
    lda     length_received
    cmp     #<(DNS_BUFFER_SIZE + 1)
    lda     length_received + 1
    sbc     #>(DNS_BUFFER_SIZE + 1)
    bcc     parse_answer

    lda     #<DNS_BUFFER_SIZE
    sta     length_received
    lda     #>DNS_BUFFER_SIZE
    sta     length_received + 1

; **********************************************************************
; Read the answer from the dns server
; **********************************************************************
; Header : ID (2), flags (2), QDCOUNT (2), ANCOUNT (2), NSCOUNT (2), ARCOUNT (2)
; Then QDCOUNT questions : QNAME, QTYPE (2), QCLASS (2)
; Then ANCOUNT resource records : NAME, TYPE (2), CLASS (2), TTL (4), RDLENGTH (2), RDATA
;
; A NAME is a list of labels ended by 0, or ended by a compression pointer :
; 2 bytes, the 2 high bits set (11xxxxxx xxxxxxxx), the 14 bits are the offset
; of the rest of the name in the packet. Ex : "c0 0c" = name at offset 12.
; A pointer always ends the name : dns_skip_name skips a name without following it,
; dns_read_name follows the pointers to decode the name of the A record.

parse_answer:
    ; dns_ptr = buffer, dns_end = buffer + length
    lda     buffer_ptr
    sta     dns_ptr
    clc
    adc     length_received
    sta     dns_end

    lda     buffer_ptr + 1
    sta     dns_ptr + 1
    adc     length_received + 1
    sta     dns_end + 1

    lda     #DNS_HEADER_LENGTH
    ldx     #$00
    jsr     dns_check_avail
    jcc     malformed

    ; Same ID as the query ?
    ldy     #$00
    lda     (dns_ptr),y
    cmp     header2
    jne     malformed

    iny
    lda     (dns_ptr),y
    cmp     header2 + 1
    jne     malformed

    ; QR bit must be set (answer)
    iny
    lda     (dns_ptr),y
    jpl     malformed

    ; RCODE
    iny
    lda     (dns_ptr),y
    and     #$0F
    beq     rcode_ok

    ldx     #NETDB_HOST_NOT_FOUND
    cmp     #DNS_RCODE_NXDOMAIN
    beq     return_dns_error

    ldx     #NETDB_TRY_AGAIN
    cmp     #DNS_RCODE_SERVFAIL
    beq     return_dns_error

    ldx     #NETDB_NO_RECOVERY

return_dns_error:
    jmp     free_buffer_and_return_error

rcode_ok:
    ; QDCOUNT (big endian)
    ldy     #$04
    lda     (dns_ptr),y
    sta     qdcount + 1
    iny
    lda     (dns_ptr),y
    sta     qdcount

    ; ANCOUNT (big endian)
    iny
    lda     (dns_ptr),y
    sta     ancount + 1
    iny
    lda     (dns_ptr),y
    sta     ancount

    lda     #DNS_HEADER_LENGTH
    ldx     #$00
    jsr     dns_advance

skip_questions:
    lda     qdcount
    ora     qdcount + 1
    beq     read_answers

    jsr     dns_skip_name
    jcc     malformed

    ; Skip QTYPE and QCLASS
    lda     #$04
    ldx     #$00
    jsr     dns_check_avail
    jcc     malformed

    lda     #$04
    ldx     #$00
    jsr     dns_advance

    ; qdcount--
    lda     qdcount
    bne     dec_qdcount_low
    dec     qdcount + 1

dec_qdcount_low:
    dec     qdcount
    jmp     skip_questions

read_answers:
    lda     ancount
    ora     ancount + 1
    jeq     no_data

    ; Keep the position of the name of the record
    lda     dns_ptr
    sta     record_name
    lda     dns_ptr + 1
    sta     record_name + 1

    jsr     dns_skip_name
    jcc     malformed

    ; TYPE (2), CLASS (2), TTL (4), RDLENGTH (2)
    lda     #10
    ldx     #$00
    jsr     dns_check_avail
    jcc     malformed

    ; RDLENGTH (big endian)
    ldy     #$08
    lda     (dns_ptr),y
    sta     rdlength + 1
    iny
    lda     (dns_ptr),y
    sta     rdlength

    ; TYPE = A ?
    ldy     #$00
    lda     (dns_ptr),y
    bne     next_answer
    iny
    lda     (dns_ptr),y
    cmp     #DNS_TYPE_A
    bne     next_answer

    ; CLASS = IN ?
    iny
    lda     (dns_ptr),y
    bne     next_answer
    iny
    lda     (dns_ptr),y
    cmp     #DNS_CLASS_IN
    bne     next_answer

    ; RDLENGTH = 4 ?
    lda     rdlength + 1
    bne     next_answer
    lda     rdlength
    cmp     #$04
    bne     next_answer

    ; Fixed part + 4 bytes of the IP
    lda     #10 + 4
    ldx     #$00
    jsr     dns_check_avail
    jcc     malformed

    ldy     #10
    ldx     #$00

copy_ip:
    lda     (dns_ptr),y
    sta     netdb_h_addr,x
    iny
    inx
    cpx     #$04
    bne     copy_ip

    ; Decode the name of the record (it can use compression)
    lda     record_name
    sta     name_ptr
    lda     record_name + 1
    sta     name_ptr + 1
    jsr     dns_read_name

    mfree   (buffer_ptr)

    lda     netdb_h_addr + 2
    sta     TR0
    lda     netdb_h_addr + 3
    sta     TR1

    ldx     netdb_h_addr + 2
    ldy     netdb_h_addr + 1
    lda     netdb_h_addr
    rts

next_answer:
    ; Not an IPv4 address (CNAME...) : skip fixed part and RDATA
    lda     #10
    ldx     #$00
    jsr     dns_advance

    lda     rdlength
    ldx     rdlength + 1
    jsr     dns_check_avail
    jcc     malformed

    lda     rdlength
    ldx     rdlength + 1
    jsr     dns_advance

    ; ancount--
    lda     ancount
    bne     dec_ancount_low
    dec     ancount + 1

dec_ancount_low:
    dec     ancount
    jmp     read_answers

no_data:
    ldx     #NETDB_NO_DATA
    jmp     free_buffer_and_return_error

malformed:
    ldx     #NETDB_NO_RECOVERY
    jmp     free_buffer_and_return_error

close_socket_and_return_error:
    ; X = error code
    stx     error_code
    CLOSE_SOCKET current_socket
    ldx     error_code

free_buffer_and_return_error:
    ; X = error code
    stx     error_code
    mfree   (buffer_ptr)
    ldx     error_code
    lda     #$00
    rts
.endproc

.proc dns_skip_name
    ;;@brief Skip an encoded name at dns_ptr, the name can end with a compression pointer.
    ;;@returnsC 1 if the name is skipped, 0 if the name is malformed or truncated

loop:
    lda     #$01
    ldx     #$00
    jsr     dns_check_avail
    bcc     fail

    ldy     #$00
    lda     (dns_ptr),y
    beq     end_of_name ; Root label : end of the name

    cmp     #$C0
    bcs     pointer     ; 11xxxxxx : compression pointer

    cmp     #$40
    bcs     fail        ; 01xxxxxx and 10xxxxxx are not used

    ; Label : length byte + length chars (A <= 63)
    clc
    adc     #$01
    pha
    ldx     #$00
    jsr     dns_check_avail
    pla
    bcc     fail

    ldx     #$00
    jsr     dns_advance
    jmp     loop

pointer:
    ; The pointer is 2 bytes and ends the name
    lda     #$02
    ldx     #$00
    jsr     dns_check_avail
    bcc     fail

    lda     #$02
    bne     skip_and_exit ; Always

end_of_name:
    lda     #$01

skip_and_exit:
    ldx     #$00
    jsr     dns_advance
    sec
    rts

fail:
    clc
    rts
.endproc

.proc dns_read_name
    ;;@brief Decode the name at name_ptr into netdb_h_name ("www.oric.org", null terminated), following the compression pointers.
    ;;@inputMEM_TR2 Ptr (2 bytes, TR2 and TR3) to the encoded name in the packet
    ;;@note A name longer than 63 chars is truncated. A malformed name stops the decoding (netdb_h_name keeps what has been decoded).

    lda     #$00
    sta     name_length
    sta     name_jumps
    sta     netdb_h_name

loop:
    jsr     name_check_end
    bcc     done

    ldy     #$00
    lda     (name_ptr),y
    beq     done        ; Root label : end of the name

    cmp     #$C0
    bcs     pointer     ; Compression pointer

    cmp     #$40
    bcs     done        ; Not used : malformed

    ; Label : length byte + chars
    sta     label_length

    ; '.' between labels
    lda     name_length
    beq     copy_char

    lda     #'.'
    jsr     add_char

copy_char:
    jsr     inc_name_ptr
    jsr     name_check_end
    bcc     done

    ldy     #$00
    lda     (name_ptr),y
    jsr     add_char

    dec     label_length
    bne     copy_char

    ; Next label
    jsr     inc_name_ptr
    jmp     loop

pointer:
    ; 6 high bits of the offset
    and     #$3F
    sta     offset_high

    ; Max DNS_MAX_JUMPS pointers (a pointer can point to itself)
    inc     name_jumps
    lda     name_jumps
    cmp     #DNS_MAX_JUMPS + 1
    bcs     done

    ; Low byte of the offset must be in the packet
    jsr     inc_name_ptr
    jsr     name_check_end
    bcc     done

    ; name_ptr = buffer + offset (14 bits)
    ldy     #$00
    lda     (name_ptr),y
    clc
    adc     buffer_ptr
    sta     name_ptr
    lda     offset_high
    adc     buffer_ptr + 1
    sta     name_ptr + 1
    jmp     loop

done:
    rts

inc_name_ptr:
    inc     name_ptr
    bne     @out
    inc     name_ptr + 1

@out:
    rts

add_char:
    ; Add A to netdb_h_name (if there is room) and keep it null terminated
    ldx     name_length
    cpx     #NETDB_H_NAME_SIZE - 1
    bcs     @full

    sta     netdb_h_name,x
    inx
    stx     name_length
    lda     #$00
    sta     netdb_h_name,x

@full:
    rts

name_check_end:
    ; C = 1 if name_ptr < dns_end (one byte available), else C = 0
    lda     name_ptr
    cmp     dns_end
    lda     name_ptr + 1
    sbc     dns_end + 1
    bcs     @end

    sec
    rts

@end:
    clc
    rts

name_length:
    .res 1

name_jumps:
    .res 1

label_length:
    .res 1

offset_high:
    .res 1
.endproc

.proc dns_check_avail
    ;;@brief Check that AX bytes are available from dns_ptr in the packet.
    ;;@inputA Low byte of the number of bytes
    ;;@inputX High byte of the number of bytes
    ;;@returnsC 1 if dns_ptr + AX <= dns_end, else 0

    clc
    adc     dns_ptr
    sta     check_avail_tmp
    txa
    adc     dns_ptr + 1
    sta     check_avail_tmp + 1
    bcs     not_available ; Overflow

    ; dns_end >= dns_ptr + AX ?
    lda     dns_end
    cmp     check_avail_tmp
    lda     dns_end + 1
    sbc     check_avail_tmp + 1
    rts

not_available:
    clc
    rts
.endproc

.proc dns_advance
    ;;@brief dns_ptr += AX
    ;;@inputA Low byte of the number of bytes
    ;;@inputX High byte of the number of bytes

    clc
    adc     dns_ptr
    sta     dns_ptr
    txa
    adc     dns_ptr + 1
    sta     dns_ptr + 1
    rts
.endproc

.proc dns_select_server
    ;;@brief Copy into netdb_dns_used the DNS server to use : dns1 if it's not 0.0.0.0, else the DNS 1 (or DNS 2) of the kernel (DHCP), else dns_default (8.8.8.8).
    ;;@modifyMEM_RES Ptr to the buffer returned by the kernel
    ;;@modifyMEM_TR6 (XMALLOC in the kernel)
    ;;@modifyMEM_TR7 (XMALLOC in the kernel)

    ; dns1 set by the program ?
    ldx     #$00
    jsr     copy_ip_from_dns1
    bne     done

    ; Ask the kernel. X = $FF before the call : a kernel without KERNEL_GET_NETWORK_INFO
    ; returns from XBANK without setting X, so X is not KERNEL_NETWORK_INFO_OK
    ldx     #$FF
    lda     #KERNEL_GET_NETWORK_INFO
    BRK_TELEMON KERNEL_NETWORK_ROUTINES_NUMBER
    cpx     #KERNEL_NETWORK_INFO_OK
    bne     use_default        ; Network not started, no memory or old kernel : nothing to free

    ; A/Y = buffer, NULL is not expected with X = OK, but don't read it
    sta     network_info_ptr
    sty     network_info_ptr + 1
    sta     RES
    sty     RES + 1
    ora     RES + 1
    beq     use_default

    ldy     #NETWORK_INFO_DNS1
    jsr     copy_ip_from_network_info
    bne     free_network_info

    ; DNS 1 is 0.0.0.0 : try DNS 2
    ldy     #NETWORK_INFO_DNS2
    jsr     copy_ip_from_network_info

free_network_info:
    ; Keep Z (Z = 1 : no DNS from the kernel) : mfree modifies the flags
    php
    mfree   (network_info_ptr)
    plp
    bne     done

use_default:
    ldx     #$00

@copy:
    lda     dns_default,x
    sta     netdb_dns_used,x
    inx
    cpx     #$04
    bne     @copy

done:
    rts

copy_ip_from_dns1:
    ; netdb_dns_used = dns1. Returns Z = 1 if the IP is 0.0.0.0
    lda     #$00
    sta     ip_or

@loop:
    lda     dns1,x
    sta     netdb_dns_used,x
    ora     ip_or
    sta     ip_or
    inx
    cpx     #$04
    bne     @loop

    lda     ip_or
    rts

copy_ip_from_network_info:
    ; netdb_dns_used = 4 bytes at (RES),y. Returns Z = 1 if the IP is 0.0.0.0
    lda     #$00
    sta     ip_or
    ldx     #$00

@loop:
    lda     (RES),y
    sta     netdb_dns_used,x
    ora     ip_or
    sta     ip_or
    iny
    inx
    cpx     #$04
    bne     @loop

    lda     ip_or
    rts

ip_or:
    .res 1

network_info_ptr:
    .res 2
.endproc

dns1:
    ; IP of the DNS server set by the program (exported : network order).
    ; 0.0.0.0 : use the DNS of the kernel (DHCP)
    .byte 0, 0, 0, 0

dns_default:
    ; DNS server used when dns1 is 0.0.0.0 and the kernel gives no DNS
    .byte 8, 8, 8, 8

netdb_dns_used:
    ; DNS server used by the last query (network order)
    .res 4

dns_server_ptr:
    .addr netdb_dns_used

dns_port:
    .byte >DNS_PORT, <DNS_PORT ; Network order : high byte first

query_ptr:
    .addr header2

current_socket:
    .res 1

error_code:
    .res 1

buffer_ptr:
    .res 2

query_length:
    .res 2

length_received:
    .res 2

qdcount:
    .res 2

ancount:
    .res 2

rdlength:
    .res 2

record_name:
    .res 2

check_avail_tmp:
    .res 2

netdb_h_addr:
    ; IPv4 address found (network order)
    .res 4

netdb_h_name:
    ; Name of the A record found (null terminated)
    .res NETDB_H_NAME_SIZE

header2:
    .byte $01,$20  ;- ID
    .byte $01,$00  ;- Query parameters (recursion desired)
    .byte $00,$01  ;- Number of questions
    .byte $00,$00  ;- Number of answers
    .byte $00,$00  ;- Number of authority records
    .byte $00,$00  ;- Number of additional records

query2:
    ; QNAME, QTYPE, QCLASS are built here by gethostbyname
    .byte $03
    .byte "XXX"
    .byte $04
    .byte "oric"
    .byte $03
    .byte "org"
    .byte $00     ;- zero byte to end the QNAME
    .byte $00,$01 ;- QTYPE
    .byte $00,$01 ;- QCLASS
    .res 30

; Answer with compression (dig www.yahoo.fr) : 3 answers, CNAME, CNAME, A
;         0x0000:  4500 00d9 31af 0000 4011 c41f c0a8 014d  E...1...@......M
;         0x0010:  c0a8 01a8 0035 00c8 00c5 8b22 0120 8180  .....5....."....
;         0x0020:  0001 0003 0004 0000 0377 7777 0579 6168  .........www.yah
;         0x0030:  6f6f 0266 7200 0001 0001 c00c 0005 0001  oo.fr...........
;         0x0040:  0000 00cf 000e 0272 6305 7961 686f 6f03  .......rc.yahoo.
;         0x0050:  636f 6d00 c02a 0005 0001 0000 00cf 0016  com..*..........
;         0x0060:  0373 7263 0367 3033 0879 6168 6f6f 646e  .src.g03.yahoodn
;         0x0070:  7303 6e65 7400 c044 0001 0001 0000 00d1  s.net..D........
;         0x0080:  0004 d452 6496 c048 0002 0001 0002 a2a4  ...Rd..H........
; DNS packet starts at 0x001c (ID 0120). "c0 0c" = www.yahoo.fr, "c0 2a" = rc.yahoo.com,
; "c0 44" = src.g03.yahoodns.net, A = 212.82.100.150
; The A record name is "c0 44" : netdb_h_name = "src.g03.yahoodns.net"
