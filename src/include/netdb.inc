; struct hostent {
;     char  *h_name;        // Nom officiel de l'hôte
;     char **h_aliases;     // Liste des noms alternatifs (alias)
;     int    h_addrtype;    // Type d'adresse (généralement AF_INET pour IPv4)
;     int    h_length;      // Longueur des adresses en octets
;     char **h_addr_list;   // Liste des adresses de l'hôte (tableau de pointeurs)
; };



.struct hostent
    h_name     .res 100 ; Nom officiel de l'hôte
    h_addrtype .res 1;  ; Type d'adresse (généralement AF_INET pour IPv4)
    h_length   .res 1   ; Longueur des adresses en octets
.endstruct


; Error codes returned in X by gethostbyname when A = 0
; (values follow h_errno, they do not overlap socket errno values)
NETDB_HOST_NOT_FOUND = 1 ; NXDOMAIN : the name does not exist
NETDB_TRY_AGAIN      = 2 ; SERVFAIL : temporary failure on the dns server
NETDB_NO_RECOVERY    = 3 ; Bad name, malformed answer, refused query...
NETDB_NO_DATA        = 4 ; The name exists but has no IPv4 (A) record
NETDB_NO_MEMORY      = 5 ; malloc failed
