.macro  BRK_KERNEL   value
        .byte $00,value
.endmacro

; Error codes returned in X by gethostbyname when A = 0
; (values follow h_errno, they do not overlap socket errno values)
NETDB_HOST_NOT_FOUND = 1 ; NXDOMAIN : the name does not exist
NETDB_TRY_AGAIN      = 2 ; SERVFAIL : temporary failure on the dns server
NETDB_NO_RECOVERY    = 3 ; Bad name, malformed answer, refused query...
NETDB_NO_DATA        = 4 ; The name exists but has no IPv4 (A) record
NETDB_NO_MEMORY      = 5 ; malloc failed

