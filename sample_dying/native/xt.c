/* The C side of the dying sample: called from Native.fsx through P/Invoke. */
#include <stdlib.h>

/* a plain function */
int xt_add(int a, int b) { return a + b; }

/* writes through a null pointer: SIGSEGV, which ends the whole REPL */
int xt_crash(int a) {
  volatile int *p = 0;
  *p = a;
  return a;
}

/* reads one past the end of a heap block: ASan reports it and ends the
   whole REPL (exit 1) */
int xt_oob(int n) {
  int *a = malloc(sizeof(int) * n);
  for (int i = 0; i < n; i++) a[i] = i;
  int r = a[n];
  free(a);
  return r;
}
