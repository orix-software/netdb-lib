struct hostent *gethostbyname(const char *name);

/* Error of the last gethostbyname call (when it returns NULL) */
extern unsigned char h_errno;

/* DNS server forced by the program (4 bytes, network order).
   0.0.0.0 (default) : gethostbyname uses the DNS given by the DHCP (read in the kernel),
   or 8.8.8.8 if the kernel gives no DNS */
extern unsigned char netdb_dns_server[4];

/* DNS server used by the last gethostbyname call (4 bytes, network order) */
extern unsigned char netdb_dns_used[4];

#define HOST_NOT_FOUND 1 /* NXDOMAIN : the name does not exist */
#define TRY_AGAIN      2 /* SERVFAIL : temporary failure on the DNS server */
#define NO_RECOVERY    3 /* Bad name, malformed answer, refused query */
#define NO_DATA        4 /* The name exists but has no IPv4 (A) record */
#define NETDB_NO_MEMORY 5 /* malloc failed */
/* Other values : socket errors (ENETDOWN 50, EHOSTUNREACH 65, ETIMEDOUT 60) */

#define h_addr h_addr_list[0]

#define INET6_ADDRSTRLEN 46

struct hostent {
    char  *h_name;        // Nom officiel de l'hôte
    char **h_aliases;     // Liste des noms alternatifs (alias)
    int    h_addrtype;    // Type d'adresse (généralement AF_INET pour IPv4)
    int    h_length;      // Longueur des adresses en octets
    char **h_addr_list;   // Liste des adresses de l'hôte (tableau de pointeurs)
};


struct addrinfo {
    int              ai_flags;     // Options de la requête (AI_PASSIVE, AI_CANONNAME, etc.)
    int              ai_family;    // Famille d'adresses (AF_INET, AF_INET6, AF_UNSPEC, etc.)
    int              ai_socktype;  // Type de socket (SOCK_STREAM, SOCK_DGRAM, etc.)
    int              ai_protocol;  // Protocole (habituellement 0 pour utiliser le protocole par défaut)
    size_t           ai_addrlen;   // Longueur de la structure d'adresse
    //struct sockaddr *ai_addr;      // Pointeur vers une structure sockaddr contenant l'adresse
    char            *ai_canonname; // Nom canonique (si AI_CANONNAME est défini)
    //struct addrinfo *ai_next;      // Pointeur vers la prochaine structure dans la liste liée
};