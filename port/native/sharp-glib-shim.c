/*
 * Isolate sharp's direct libvips/GLib calls from Electron's system GLib.
 *
 * On Linux, Electron links the system GLib while libvips bundles and exports
 * its own GLib copy (https://github.com/electron/electron/issues/46323).
 * The patched sharp-addon dynamic symbols point the seven GLib entry points
 * used by sharp at these vips_g_* wrappers. Each wrapper resolves the symbol
 * from the already-loaded libvips-cpp.so via dlopen(RTLD_NOLOAD)/dlsym so the
 * object passed between sharp and libvips always belongs to libvips's GLib.
 *
 * libvips-cpp.so is also marked DF_SYMBOLIC so its own internal GLib calls do
 * not interpose onto Electron's system GLib.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <link.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef void *gpointer;
typedef unsigned long gsize;
typedef unsigned long gulong;
typedef unsigned int guint;
typedef int gboolean;
typedef long gssize;
typedef void (*GCallback)(void);

static void *vips_handle = NULL;
static char vips_path[4096];

static int find_vips(struct dl_phdr_info *info, size_t size, void *data) {
  (void)size;
  (void)data;
  const char *name = info->dlpi_name;
  if (name != NULL && strstr(name, "libvips-cpp.so") != NULL) {
    strncpy(vips_path, name, sizeof(vips_path) - 1);
    vips_path[sizeof(vips_path) - 1] = '\0';
    return 1;
  }
  return 0;
}

static void *resolve_vips(const char *name) {
  if (vips_handle == NULL) {
    dl_iterate_phdr(find_vips, NULL);
    if (vips_path[0] == '\0') return NULL;
    vips_handle = dlopen(vips_path, RTLD_NOW | RTLD_NOLOAD);
    if (vips_handle == NULL) vips_handle = dlopen(vips_path, RTLD_NOW | RTLD_LOCAL);
  }
  return vips_handle == NULL ? NULL : dlsym(vips_handle, name);
}

static void *must_resolve(const char *name) {
  void *symbol = resolve_vips(name);
  if (symbol == NULL) abort();
  return symbol;
}

gpointer vips_g_object_ref(gpointer object) {
  typedef gpointer (*fn_t)(gpointer);
  static fn_t fn;
  if (fn == NULL) fn = (fn_t)must_resolve("g_object_ref");
  return fn(object);
}

void vips_g_object_unref(gpointer object) {
  typedef void (*fn_t)(gpointer);
  static fn_t fn;
  if (fn == NULL) fn = (fn_t)must_resolve("g_object_unref");
  fn(object);
}

gpointer vips_g_malloc(gsize n_bytes) {
  typedef gpointer (*fn_t)(gsize);
  static fn_t fn;
  if (fn == NULL) fn = (fn_t)must_resolve("g_malloc");
  return fn(n_bytes);
}

void vips_g_free(gpointer mem) {
  typedef void (*fn_t)(gpointer);
  static fn_t fn;
  if (fn == NULL) fn = (fn_t)must_resolve("g_free");
  fn(mem);
}

gulong vips_g_signal_connect_data(gpointer instance, const char *detailed_signal,
    GCallback c_handler, gpointer data, void *destroy_data, int connect_flags) {
  typedef gulong (*fn_t)(gpointer, const char *, GCallback, gpointer, void *, int);
  static fn_t fn;
  if (fn == NULL) fn = (fn_t)must_resolve("g_signal_connect_data");
  return fn(instance, detailed_signal, c_handler, data, destroy_data, connect_flags);
}

guint vips_g_log_set_handler(const char *log_domain, guint log_levels,
    void *log_func, gpointer user_data) {
  typedef guint (*fn_t)(const char *, guint, void *, gpointer);
  static fn_t fn;
  if (fn == NULL) fn = (fn_t)must_resolve("g_log_set_handler");
  return fn(log_domain, log_levels, log_func, user_data);
}

gboolean vips_g_utf8_validate(const char *str, gssize max_len, const char **end) {
  typedef gboolean (*fn_t)(const char *, gssize, const char **);
  static fn_t fn;
  if (fn == NULL) fn = (fn_t)must_resolve("g_utf8_validate");
  return fn(str, max_len, end);
}
