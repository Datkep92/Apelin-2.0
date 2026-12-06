// tsidx — in ra danh sách khai báo (ký hiệu) của tệp mã nguồn, dùng tree-sitter
// đã đóng gói sẵn trong Packages/Runestone. Mỗi dòng:
//   tệp<TAB>dòng_đầu<TAB>dòng_cuối<TAB>loại<TAB>chứa_trong<TAB>tên
// Dựng bằng clang trên máy; xem Scripts/code-index.py (nó tự dựng và tự ký).

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#include "tree_sitter/api.h"

const TSLanguage *tree_sitter_swift(void);
const TSLanguage *tree_sitter_objc(void);
const TSLanguage *tree_sitter_c(void);
const TSLanguage *tree_sitter_python(void);

#define MAX_DEPTH 64
#define NAME_MAX_LEN 200

static const char *type_of(TSNode n) { return ts_node_type(n); }

static int ends_with(const char *s, const char *suffix) {
  size_t a = strlen(s), b = strlen(suffix);
  if (b > a) return 0;
  return strcmp(s + (a - b), suffix) == 0;
}

static int is_decl(const char *t) {
  if (ends_with(t, "_declaration")) return 1;
  static const char *extra[] = {"enum_entry", "protocol_function_definition", NULL};
  for (int i = 0; extra[i]; i++)
    if (strcmp(t, extra[i]) == 0) return 1;
  return 0;
}

// Lấy tên của một khai báo: ưu tiên field "name", rồi "type" (extension), rồi
// đứa con định danh đầu tiên (property_declaration, enum_entry).
static int identifier_like(const char *t) {
  return strcmp(t, "simple_identifier") == 0 || strcmp(t, "type_identifier") == 0 ||
         strcmp(t, "user_type") == 0 || strcmp(t, "identifier") == 0 ||
         strcmp(t, "field_identifier") == 0 || strcmp(t, "operator") == 0;
}

static void copy_text(const char *src, TSNode n, char *dst, size_t cap) {
  uint32_t s = ts_node_start_byte(n), e = ts_node_end_byte(n);
  size_t len = e > s ? e - s : 0;
  if (len >= cap) len = cap - 1;
  memcpy(dst, src + s, len);
  dst[len] = 0;
  // gộp khoảng trắng / xuống dòng để một dòng TSV không vỡ
  for (size_t i = 0; i < len; i++)
    if (dst[i] == '\n' || dst[i] == '\r' || dst[i] == '\t') dst[i] = ' ';
}

static int find_name(TSNode n, const char *src, char *dst, size_t cap, int depth) {
  if (depth > 8) return 0;
  TSNode m = ts_node_child_by_field_name(n, "name", 4);
  if (!ts_node_is_null(m)) {
    copy_text(src, m, dst, cap);
    return dst[0] != 0;
  }
  m = ts_node_child_by_field_name(n, "type", 4);
  if (!ts_node_is_null(m)) {
    copy_text(src, m, dst, cap);
    return dst[0] != 0;
  }
  uint32_t count = ts_node_child_count(n);
  for (uint32_t i = 0; i < count; i++) {
    TSNode c = ts_node_child(n, i);
    if (identifier_like(type_of(c))) {
      copy_text(src, c, dst, cap);
      return dst[0] != 0;
    }
    if (find_name(c, src, dst, cap, depth + 1)) return 1;
  }
  return 0;
}

static void walk(TSNode n, const char *file, const char *src, const char *container,
                 FILE *out);

static void emit(TSNode n, const char *file, const char *src, const char *container,
                 FILE *out) {
  char name[NAME_MAX_LEN];
  name[0] = 0;
  if (!find_name(n, src, name, sizeof name, 0)) return;
  fprintf(out, "%s\t%u\t%u\t%s\t%s\t%s\n", file, ts_node_start_point(n).row + 1,
          ts_node_end_point(n).row + 1, type_of(n), container && container[0] ? container : "-",
          name);
  uint32_t count = ts_node_child_count(n);
  for (uint32_t i = 0; i < count; i++)
    walk(ts_node_child(n, i), file, src, name, out);
}

static void walk(TSNode n, const char *file, const char *src, const char *container,
                 FILE *out) {
  const char *t = type_of(n);
  if (is_decl(t)) {
    emit(n, file, src, container, out);
    return;
  }
  uint32_t count = ts_node_child_count(n);
  for (uint32_t i = 0; i < count; i++)
    walk(ts_node_child(n, i), file, src, container, out);
}

static const TSLanguage *pick(const char *path) {
  size_t len = strlen(path);
  const char *dot = strrchr(path, '.');
  if (!dot) return NULL;
  if (strcmp(dot, ".swift") == 0) return tree_sitter_swift();
  if (strcmp(dot, ".m") == 0 || strcmp(dot, ".mm") == 0 || strcmp(dot, ".h") == 0)
    return tree_sitter_objc();
  if (strcmp(dot, ".c") == 0) return tree_sitter_c();
  if (strcmp(dot, ".py") == 0) return tree_sitter_python();
  (void)len;
  return NULL;
}

static char *slurp(const char *path, long *out_len) {
  FILE *f = fopen(path, "rb");
  if (!f) return NULL;
  if (fseek(f, 0, SEEK_END) != 0) {
    fclose(f);
    return NULL;
  }
  long n = ftell(f);
  if (n < 0) {
    fclose(f);
    return NULL;
  }
  rewind(f);
  char *b = malloc((size_t)n + 1);
  if (!b) {
    fclose(f);
    return NULL;
  }
  size_t got = fread(b, 1, (size_t)n, f);
  fclose(f);
  b[got] = 0;
  *out_len = (long)got;
  return b;
}

int main(int argc, char **argv) {
  if (argc < 2) {
    fprintf(stderr, "usage: tsidx <tệp>...\n");
    return 2;
  }
  TSParser *parser = ts_parser_new();
  const TSLanguage *swift = NULL;
  for (int i = 1; i < argc; i++) {
    const char *path = argv[i];
    const TSLanguage *lang = pick(path);
    if (!lang) continue;
    if (lang == swift || (swift == NULL && strcmp(strrchr(path, '.'), ".swift") == 0))
      swift = lang;
    if (!ts_parser_set_language(parser, lang)) {
      fprintf(stderr, "grammar-mismatch\t%s\n", path);
      continue;
    }
    long len = 0;
    char *src = slurp(path, &len);
    if (!src) {
      fprintf(stderr, "unreadable\t%s\n", path);
      continue;
    }
    TSTree *tree = ts_parser_parse_string(parser, NULL, src, (uint32_t)len);
    if (!tree) {
      fprintf(stderr, "unparsed\t%s\n", path);
      free(src);
      continue;
    }
    TSNode root = ts_tree_root_node(tree);
    if (ts_node_has_error(root)) fprintf(stderr, "parse-error\t%s\n", path);
    walk(root, path, src, "", stdout);
    ts_tree_delete(tree);
    free(src);
  }
  ts_parser_delete(parser);
  return 0;
}
