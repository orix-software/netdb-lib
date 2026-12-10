.include "telestrat.inc"

.include "SDK_conio.mac"
.include "SDK_print.mac"

.include "socket.inc"
.include "ch395.inc"
.include "netdb.inc"

; Get error Code, and displays right error code
.proc netdberror
    ;@brief Display the error code for gethostbyname.
    cpx     #INVALID_SOCKET
    beq     @invalid_socket_error

    cpx     #EISCONN
    beq     @already_open_socket_error

    cpx     #ETIMEDOUT
    beq     @timeout_error

    cpx     #NETDB_HOST_NOT_FOUND
    beq     @host_not_found_error

    cpx     #NETDB_TRY_AGAIN
    beq     @try_again_error

    cpx     #NETDB_NO_RECOVERY
    beq     @no_recovery_error

    cpx     #NETDB_NO_DATA
    beq     @no_data_error

    cpx     #NETDB_NO_MEMORY
    beq     @no_memory_error

    print   unknown_error

    rts

@invalid_socket_error:
    print invalid_socket_error_str
    rts

@already_open_socket_error:
    print already_open_socket_error_str
    rts

@timeout_error:
    print timeout_error_str
    rts

@host_not_found_error:
    print host_not_found_error_str
    rts

@try_again_error:
    print try_again_error_str
    rts

@no_recovery_error:
    print no_recovery_error_str
    rts

@no_data_error:
    print no_data_error_str
    rts

@no_memory_error:
    print no_memory_error_str
    rts

unknown_error:
    .byte "[GethostByName] Unknown error",$0A,$0D,00

invalid_socket_error_str:
    .byte "[GethostByName] Invalid socket error",$0A,$0D,00

already_open_socket_error_str:
    .asciiz "[GethostByName] Socket already open error"

timeout_error_str:
    .byte "[GethostByName] Timeout",$0A,$0D,00

host_not_found_error_str:
    .byte "[GethostByName] Host not found",$0A,$0D,00

try_again_error_str:
    .byte "[GethostByName] DNS server failure, try again",$0A,$0D,00

no_recovery_error_str:
    .byte "[GethostByName] Bad name or bad DNS answer",$0A,$0D,00

no_data_error_str:
    .byte "[GethostByName] No IPv4 address for this host",$0A,$0D,00

no_memory_error_str:
    .byte "[GethostByName] Out of memory",$0A,$0D,00
.endproc
