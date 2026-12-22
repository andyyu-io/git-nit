#define _XOPEN_SOURCE 600
#include <fcntl.h>
#include <stdlib.h>

#include <caml/alloc.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>
#include <caml/unixsupport.h>

/* A new pseudo-terminal: its master's descriptor and its slave's path. */
value git_nit_test_open_pty(value unit)
{
  CAMLparam1(unit);
  CAMLlocal1(pty);
  int master = posix_openpt(O_RDWR | O_NOCTTY);
  if (master == -1 || grantpt(master) == -1 || unlockpt(master) == -1)
    uerror("open_pty", Nothing);
  pty = caml_alloc_tuple(2);
  Store_field(pty, 0, Val_int(master));
  Store_field(pty, 1, caml_copy_string(ptsname(master)));
  CAMLreturn(pty);
}
