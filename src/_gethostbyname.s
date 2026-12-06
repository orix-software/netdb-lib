;struct hostent  *gethostbyname(const char *name);

.export _gethostbyname

.import gethostbyname

.importzp tmp0

.proc _gethostbyname
    ;;@brief Get host information by name.
    ;;@proto struct hostent *gethostbyname(const char *name);
    ;;@param name The host name (hostname or address string).

    jmp     gethostbyname
.endproc
