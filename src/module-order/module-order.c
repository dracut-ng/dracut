#define _GNU_SOURCE

#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>

typedef struct {
        char **items;
        size_t count;
        size_t capacity;
} StringList;

typedef struct {
        char *name;
        char *dir;
        StringList before;
        StringList after;
        size_t *edges;
        size_t edge_count;
        size_t edge_capacity;
        size_t indegree;
        int has_config;
        int numeric_prefix;
        int is_virtual;
        int processed;
} Module;

typedef struct {
        Module *modules;
        size_t count;
        size_t capacity;
        size_t real_count;
} Graph;

static void fatal_message(const char *format, ...)
{
        va_list ap;

        fputs("dracut[F]: ", stderr);
        va_start(ap, format);
        vfprintf(stderr, format, ap);
        va_end(ap);
        fputc('\n', stderr);
}

static void warning_message(const char *format, ...)
{
        va_list ap;

        fputs("dracut[W]: ", stderr);
        va_start(ap, format);
        vfprintf(stderr, format, ap);
        va_end(ap);
        fputc('\n', stderr);
}

static void *grow_array(void *ptr, size_t *capacity, size_t needed,
                        size_t item_size)
{
        size_t new_capacity;
        void *new_ptr;

        if (needed <= *capacity)
                return ptr;

        new_capacity = *capacity ? *capacity : 8;
        while (new_capacity < needed) {
                if (new_capacity > SIZE_MAX / 2) {
                        new_capacity = needed;
                        break;
                }
                new_capacity *= 2;
        }

        if (item_size && new_capacity > SIZE_MAX / item_size) {
                fatal_message("Out of memory.");
                return NULL;
        }

        new_ptr = realloc(ptr, new_capacity * item_size);
        if (!new_ptr) {
                fatal_message("Out of memory.");
                return NULL;
        }
        *capacity = new_capacity;
        return new_ptr;
}

static char *duplicate_range(const char *text, size_t length)
{
        char *copy;

        if (length == SIZE_MAX) {
                fatal_message("Out of memory.");
                return NULL;
        }
        copy = malloc(length + 1);
        if (!copy) {
                fatal_message("Out of memory.");
                return NULL;
        }
        memcpy(copy, text, length);
        copy[length] = '\0';
        return copy;
}

static char *duplicate_string(const char *text)
{
        return duplicate_range(text, strlen(text));
}

static char *path_join(const char *directory, const char *name)
{
        size_t directory_length = strlen(directory);
        size_t name_length = strlen(name);
        int needs_slash = directory_length == 0
                          || directory[directory_length - 1] != '/';
        size_t length;
        char *path;

        if (directory_length > SIZE_MAX - name_length - 2) {
                fatal_message("Out of memory.");
                return NULL;
        }
        length = directory_length + (size_t) needs_slash + name_length;
        path = malloc(length + 1);
        if (!path) {
                fatal_message("Out of memory.");
                return NULL;
        }

        memcpy(path, directory, directory_length);
        if (needs_slash)
                path[directory_length++] = '/';
        memcpy(path + directory_length, name, name_length);
        path[length] = '\0';
        return path;
}

static void list_clear(StringList *list)
{
        size_t i;

        for (i = 0; i < list->count; i++)
                free(list->items[i]);
        list->count = 0;
}

static void list_free(StringList *list)
{
        list_clear(list);
        free(list->items);
        list->items = NULL;
        list->capacity = 0;
}

static int list_add_range(StringList *list, const char *text, size_t length)
{
        char *copy;
        char **items;

        copy = duplicate_range(text, length);
        if (!copy)
                return -1;
        if (list->count == SIZE_MAX) {
                free(copy);
                fatal_message("Out of memory.");
                return -1;
        }
        items = grow_array(list->items, &list->capacity, list->count + 1,
                           sizeof(*list->items));
        if (!items) {
                free(copy);
                return -1;
        }
        list->items = items;
        list->items[list->count++] = copy;
        return 0;
}

static int list_add(StringList *list, const char *text)
{
        return list_add_range(list, text, strlen(text));
}

static ssize_t find_module(const Graph *graph, const char *name)
{
        size_t i;

        for (i = 0; i < graph->count; i++) {
                if (strcmp(graph->modules[i].name, name) == 0)
                        return (ssize_t) i;
        }
        return -1;
}

static int append_module(Graph *graph, char *name, char *dir, int numeric_prefix,
                         int is_virtual)
{
        Module *modules;
        Module *module;

        if (graph->count == SIZE_MAX) {
                fatal_message("Out of memory.");
                return -1;
        }
        modules = grow_array(graph->modules, &graph->capacity, graph->count + 1,
                             sizeof(*graph->modules));
        if (!modules)
                return -1;
        graph->modules = modules;
        module = &graph->modules[graph->count++];
        memset(module, 0, sizeof(*module));
        module->name = name;
        module->dir = dir;
        module->numeric_prefix = numeric_prefix;
        module->is_virtual = is_virtual;
        return 0;
}

static int append_virtual(Graph *graph, const char *name)
{
        char *copy = duplicate_string(name);

        if (!copy)
                return -1;
        if (append_module(graph, copy, NULL, -1, 1) < 0) {
                free(copy);
                return -1;
        }
        return 0;
}

static void graph_free(Graph *graph)
{
        size_t i;

        for (i = 0; i < graph->count; i++) {
                Module *module = &graph->modules[i];

                free(module->name);
                free(module->dir);
                list_free(&module->before);
                list_free(&module->after);
                free(module->edges);
        }
        free(graph->modules);
        memset(graph, 0, sizeof(*graph));
}

static int is_reserved_name(const char *name)
{
        return strcmp(name, "first") == 0 || strcmp(name, "last") == 0;
}

static int discover_modules(Graph *graph, const char *root)
{
        struct dirent **entries = NULL;
        int entry_count;
        int i;
        int result = -1;

        entry_count = scandir(root, &entries, NULL, alphasort);
        if (entry_count < 0) {
                fatal_message("Cannot scan module directory '%s': %s.", root,
                              strerror(errno));
                return -1;
        }

        for (i = 0; i < entry_count; i++) {
                const char *base = entries[i]->d_name;
                const char *logical;
                char *dir = NULL;
                char *setup_path = NULL;
                char *name = NULL;
                struct stat st;
                int prefix = -1;

                if (strcmp(base, ".") == 0 || strcmp(base, "..") == 0)
                        continue;

                dir = path_join(root, base);
                if (!dir)
                        goto done;
                if (stat(dir, &st) < 0) {
                        fatal_message("Cannot inspect module directory '%s': %s.", dir,
                                      strerror(errno));
                        free(dir);
                        goto done;
                }
                if (!S_ISDIR(st.st_mode)) {
                        free(dir);
                        continue;
                }

                setup_path = path_join(dir, "module-setup.sh");
                if (!setup_path) {
                        free(dir);
                        goto done;
                }
                if (stat(setup_path, &st) < 0) {
                        int error = errno;

                        free(setup_path);
                        if (error == ENOENT || error == ENOTDIR) {
                                free(dir);
                                continue;
                        }
                        fatal_message("Cannot inspect module setup file in '%s': %s.", dir,
                                      strerror(error));
                        free(dir);
                        goto done;
                }
                free(setup_path);

                logical = base;
                if (isdigit((unsigned char) base[0])
                    && isdigit((unsigned char) base[1])) {
                        logical = base + 2;
                        prefix = (base[0] - '0') * 10 + (base[1] - '0');
                }

                if (is_reserved_name(logical)) {
                        fatal_message("Module name '%s' is reserved for ordering synchronization.",
                                      logical);
                        free(dir);
                        goto done;
                }
                if (find_module(graph, logical) >= 0) {
                        free(dir);
                        continue;
                }

                name = duplicate_string(logical);
                if (!name) {
                        free(dir);
                        goto done;
                }
                if (append_module(graph, name, dir, prefix, 0) < 0) {
                        free(name);
                        free(dir);
                        goto done;
                }
        }

        graph->real_count = graph->count;
        result = 0;

done:
        for (i = 0; i < entry_count; i++)
                free(entries[i]);
        free(entries);
        return result;
}

static char *trim_whitespace(char *text)
{
        char *end;

        while (*text && isspace((unsigned char) *text))
                text++;
        end = text + strlen(text);
        while (end > text && isspace((unsigned char) end[-1]))
                end--;
        *end = '\0';
        return text;
}

static int physical_comment(const char *line)
{
        while (*line && isspace((unsigned char) *line))
                line++;
        return *line == '#' || *line == ';';
}

static int add_values(StringList *list, char *value)
{
        char *p = value;

        if (!*p)
                return 0;
        while (*p) {
                char *start;

                while (*p && isspace((unsigned char) *p))
                        p++;
                if (!*p)
                        break;
                start = p;
                while (*p && !isspace((unsigned char) *p))
                        p++;
                if (list_add_range(list, start, (size_t) (p - start)) < 0)
                        return -1;
        }
        return 0;
}

static int process_config_line(Module *module, char *logical_line,
                               const char *path, int *in_order)
{
        char *line = trim_whitespace(logical_line);
        char *equals;
        char *key_end;
        char *p;
        char *value;
        size_t length;
        StringList *list;

        if (!*line || *line == '#' || *line == ';')
                return 0;

        length = strlen(line);
        if (length >= 3 && line[0] == '[' && line[length - 1] == ']'
            && !memchr(line + 1, ']', length - 2)) {
                *in_order = length == 7 && memcmp(line, "[Order]", 7) == 0;
                return 0;
        }

        if (!*in_order)
                return 0;

        equals = strchr(line, '=');
        if (!equals)
                goto invalid;
        key_end = line;
        while (key_end < equals && !isspace((unsigned char) *key_end))
                key_end++;
        if (key_end == line)
                goto invalid;
        p = key_end;
        while (p < equals && isspace((unsigned char) *p))
                p++;
        if (p != equals)
                goto invalid;

        *key_end = '\0';
        value = equals + 1;
        while (*value && isspace((unsigned char) *value))
                value++;

        if (strcmp(line, "Before") == 0)
                list = &module->before;
        else if (strcmp(line, "After") == 0)
                list = &module->after;
        else {
                warning_message("Unknown directive '%s' in [Order] section of %s.", line,
                                path);
                return 0;
        }

        if (!*value) {
                list_clear(list);
                return 0;
        }
        return add_values(list, value);

invalid:
        warning_message("Ignoring invalid directive '%s' in [Order] section of %s.",
                        line, path);
        return 0;
}

static int buffer_append(char **buffer, size_t *length, size_t *capacity,
                         const char *text, size_t text_length)
{
        size_t needed;
        char *new_buffer;

        if (text_length > SIZE_MAX - *length - 1) {
                fatal_message("Out of memory.");
                return -1;
        }
        needed = *length + text_length + 1;
        new_buffer = grow_array(*buffer, capacity, needed, sizeof(**buffer));
        if (!new_buffer)
                return -1;
        *buffer = new_buffer;
        memcpy(*buffer + *length, text, text_length);
        *length += text_length;
        (*buffer)[*length] = '\0';
        return 0;
}

static int parse_config(Module *module, const char *path)
{
        FILE *file;
        char *line = NULL;
        size_t line_capacity = 0;
        char *logical = NULL;
        size_t logical_length = 0;
        size_t logical_capacity = 0;
        ssize_t nread;
        int in_order = 0;
        int result = -1;

        file = fopen(path, "r");
        if (!file) {
                if (errno == ENOENT || errno == ENOTDIR)
                        return 0;
                fatal_message("Cannot open module config '%s': %s.", path,
                              strerror(errno));
                return -1;
        }

        module->has_config = 1;
        while ((nread = getline(&line, &line_capacity, file)) >= 0) {
                if (nread > 0 && line[nread - 1] == '\n')
                        line[--nread] = '\0';

                if (logical_length && physical_comment(line))
                        continue;

                if (nread > 0 && line[nread - 1] == '\\') {
                        if (buffer_append(&logical, &logical_length, &logical_capacity,
                                          line, (size_t) nread - 1) < 0
                            || buffer_append(&logical, &logical_length, &logical_capacity,
                                             " ", 1) < 0)
                                goto done;
                        continue;
                }

                if (buffer_append(&logical, &logical_length, &logical_capacity, line,
                                  (size_t) nread) < 0)
                        goto done;
                if (process_config_line(module, logical, path, &in_order) < 0)
                        goto done;
                logical_length = 0;
                logical[0] = '\0';
        }

        if (ferror(file) || !feof(file)) {
                fatal_message("Cannot read module config '%s': %s.", path,
                              strerror(errno));
                goto done;
        }
        if (logical_length
            && process_config_line(module, logical, path, &in_order) < 0)
                goto done;

        if (fclose(file) < 0) {
                file = NULL;
                fatal_message("Cannot close module config '%s': %s.", path,
                              strerror(errno));
                goto done;
        }
        file = NULL;
        result = 0;

done:
        if (file)
                fclose(file);
        free(logical);
        free(line);
        return result;
}

static int read_configs(Graph *graph)
{
        size_t i;

        for (i = 0; i < graph->real_count; i++) {
                char *path = path_join(graph->modules[i].dir, "module.conf");
                int result;

                if (!path)
                        return -1;
                result = parse_config(&graph->modules[i], path);
                free(path);
                if (result < 0)
                        return -1;
        }
        return 0;
}

static int apply_numeric_defaults(Graph *graph)
{
        size_t i;

        for (i = 0; i < graph->real_count; i++) {
                Module *module = &graph->modules[i];

                if (module->has_config)
                        continue;
                if (module->numeric_prefix >= 0 && module->numeric_prefix <= 9) {
                        if (list_add(&module->before, "first") < 0)
                                return -1;
                } else if (module->numeric_prefix >= 90
                           && module->numeric_prefix <= 99) {
                        if (list_add(&module->after, "last") < 0)
                                return -1;
                }
        }
        return 0;
}

static int add_virtual_modules(Graph *graph)
{
        if (append_virtual(graph, "first") < 0)
                return -1;
        return append_virtual(graph, "last");
}

static int add_edge(Module *from, size_t to)
{
        size_t i;
        size_t *edges;

        for (i = 0; i < from->edge_count; i++) {
                if (from->edges[i] == to)
                        return 0;
        }
        if (from->edge_count == SIZE_MAX) {
                fatal_message("Too many module ordering edges.");
                return -1;
        }
        edges = grow_array(from->edges, &from->edge_capacity, from->edge_count + 1,
                           sizeof(*from->edges));
        if (!edges)
                return -1;
        from->edges = edges;
        from->edges[from->edge_count++] = to;
        return 1;
}

static int add_order_edge(Graph *graph, size_t from, size_t to)
{
        int added = add_edge(&graph->modules[from], to);

        if (added < 0)
                return -1;
        if (added)
                graph->modules[to].indegree++;
        return 0;
}

static int build_edges(Graph *graph)
{
        size_t i;
        size_t j;

        for (i = 0; i < graph->count; i++) {
                Module *module = &graph->modules[i];

                for (j = 0; j < module->before.count; j++) {
                        ssize_t target = find_module(graph, module->before.items[j]);

                        if (target < 0)
                                continue;
                        if (add_order_edge(graph, i, (size_t) target) < 0)
                                return -1;
                }
                for (j = 0; j < module->after.count; j++) {
                        ssize_t source = find_module(graph, module->after.items[j]);

                        if (source < 0)
                                continue;
                        if (add_order_edge(graph, (size_t) source, i) < 0)
                                return -1;
                }
        }
        return 0;
}

static void mark_reaching(const Graph *graph, size_t target, unsigned char *marks)
{
        int changed = 1;

        marks[target] = 1;
        while (changed) {
                size_t i;

                changed = 0;
                for (i = 0; i < graph->count; i++) {
                        size_t j;

                        if (marks[i])
                                continue;
                        for (j = 0; j < graph->modules[i].edge_count; j++) {
                                if (marks[graph->modules[i].edges[j]]) {
                                        marks[i] = 1;
                                        changed = 1;
                                        break;
                                }
                        }
                }
        }
}

static void mark_reachable(const Graph *graph, size_t source, unsigned char *marks)
{
        int changed = 1;

        marks[source] = 1;
        while (changed) {
                size_t i;

                changed = 0;
                for (i = 0; i < graph->count; i++) {
                        size_t j;

                        if (!marks[i])
                                continue;
                        for (j = 0; j < graph->modules[i].edge_count; j++) {
                                size_t target = graph->modules[i].edges[j];

                                if (!marks[target]) {
                                        marks[target] = 1;
                                        changed = 1;
                                }
                        }
                }
        }
}

static int add_default_edges(Graph *graph)
{
        ssize_t first = find_module(graph, "first");
        ssize_t last = find_module(graph, "last");
        unsigned char *early = NULL;
        unsigned char *late = NULL;
        size_t i;
        int result = -1;

        if (first < 0 || last < 0) {
                fatal_message("Missing module ordering synchronization point.");
                return -1;
        }
        early = calloc(graph->count, sizeof(*early));
        late = calloc(graph->count, sizeof(*late));
        if (!early || !late) {
                fatal_message("Out of memory.");
                goto done;
        }

        mark_reaching(graph, (size_t) first, early);
        mark_reachable(graph, (size_t) last, late);

        for (i = 0; i < graph->real_count; i++) {
                if (!early[i] && add_order_edge(graph, (size_t) first, i) < 0)
                        goto done;
                if (!late[i] && add_order_edge(graph, i, (size_t) last) < 0)
                        goto done;
        }
        if (add_order_edge(graph, (size_t) first, (size_t) last) < 0)
                goto done;
        result = 0;

done:
        free(early);
        free(late);
        return result;
}

static int sort_graph(Graph *graph, size_t **sorted_out)
{
        size_t *sorted;
        size_t sorted_count = 0;

        if (graph->count > SIZE_MAX / sizeof(*sorted)) {
                fatal_message("Out of memory.");
                return -1;
        }
        sorted = malloc(graph->count * sizeof(*sorted));
        if (!sorted) {
                fatal_message("Out of memory.");
                return -1;
        }

        while (sorted_count < graph->count) {
                size_t i;
                ssize_t found = -1;

                for (i = 0; i < graph->count; i++) {
                        if (!graph->modules[i].processed
                            && graph->modules[i].indegree == 0
                            && (found < 0
                                || strcmp(graph->modules[i].name,
                                          graph->modules[found].name) < 0))
                                found = (ssize_t) i;
                }

                if (found < 0) {
                        fputs("dracut[F]: Module ordering dependency cycle detected between:",
                              stderr);
                        for (i = 0; i < graph->count; i++) {
                                if (!graph->modules[i].processed)
                                        fprintf(stderr, " %s", graph->modules[i].name);
                        }
                        fputs(".\n", stderr);
                        free(sorted);
                        return -1;
                }

                i = (size_t) found;
                graph->modules[i].processed = 1;
                sorted[sorted_count++] = i;
                {
                        size_t j;

                        for (j = 0; j < graph->modules[i].edge_count; j++)
                                graph->modules[graph->modules[i].edges[j]].indegree--;
                }
        }

        *sorted_out = sorted;
        return 0;
}

static int print_order(const Graph *graph, const size_t *sorted)
{
        size_t i;

        for (i = 0; i < graph->count; i++) {
                const Module *module = &graph->modules[sorted[i]];

                if (module->is_virtual)
                        continue;
                if (printf("%s\t%s\n", module->name, module->dir) < 0) {
                        fatal_message("Failed to write module order.");
                        return -1;
                }
        }
        if (fflush(stdout) == EOF) {
                fatal_message("Failed to write module order.");
                return -1;
        }
        return 0;
}

int main(int argc, char **argv)
{
        Graph graph;
        size_t *sorted = NULL;
        int result = EXIT_FAILURE;

        memset(&graph, 0, sizeof(graph));
        if (argc != 2) {
                fatal_message("Usage: dracut-module-order <modules.d>.");
                return EXIT_FAILURE;
        }

        if (discover_modules(&graph, argv[1]) < 0
            || read_configs(&graph) < 0
            || apply_numeric_defaults(&graph) < 0
            || add_virtual_modules(&graph) < 0
            || build_edges(&graph) < 0
            || add_default_edges(&graph) < 0
            || sort_graph(&graph, &sorted) < 0)
                goto done;

        if (print_order(&graph, sorted) < 0)
                goto done;
        result = EXIT_SUCCESS;

done:
        free(sorted);
        graph_free(&graph);
        return result;
}
