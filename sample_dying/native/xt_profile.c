/* Exported wrappers around LLVM's profile runtime, whose own symbols a
   shared library keeps hidden. */
void __llvm_profile_reset_counters(void);
void __llvm_profile_set_filename(const char *);
int __llvm_profile_write_file(void);
__attribute__((visibility("default"))) void xt_profile_reset(void) { __llvm_profile_reset_counters(); }
__attribute__((visibility("default"))) int xt_profile_write(const char *path) {
  __llvm_profile_set_filename(path);
  int rc = __llvm_profile_write_file();
  /* the runtime writes again at exit, to the last name set: send that away */
  __llvm_profile_set_filename("/dev/null");
  return rc;
}
