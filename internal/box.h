#ifndef INTERNAL_BOX_H                                  /*-*-C-*-vi:se ft=c:*/
#define INTERNAL_BOX_H

#include "ruby/ruby.h"          /* for VALUE */

/**
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.
 * @brief      Internal header for Ruby Box.
 */
struct rb_box_struct {
    /*
     * To retrieve Ruby::Box object that provides #require and so on.
     * That is used from load.c, etc., that uses rb_box_t internally.
     */
    VALUE box_object;
    long box_id; // box_id to generate ext filenames

    VALUE top_self;

    VALUE load_path;
    VALUE load_path_snapshot;
    VALUE load_path_check_cache;
    VALUE expanded_load_path;
    VALUE loaded_features;
    VALUE loaded_features_snapshot;
    VALUE loaded_features_realpaths;
    VALUE loaded_features_realpath_map;
    struct st_table *loaded_features_index;
    struct st_table *loading_table;
    VALUE ruby_dln_libmap;

    VALUE gvar_tbl;
    struct st_table *classext_cow_classes;

    bool is_root;
    bool is_user;
    bool is_optional;

    /*
     * A restricted box (Ruby::Box.new(project:, ...)). The policy is set once at creation and never changes; a box
     * created while a restricted box has authority inherits it, and its parent is that box.
     */
    bool is_restricted;
    struct rb_box_policy {
        VALUE project;          /* String: the real path of the project directory */
        double cpu_seconds;
        size_t memory_bytes;
        int project_fd;         /* O_PATH descriptor of the project directory, or -1 */
        int journal_fd;         /* O_PATH descriptor of the journal directory, or -1 (no journal) */
    } policy;
    const struct rb_box_struct *parent;
    VALUE eval_thread;          /* the thread running the box's current eval, or Qnil */
    VALUE ractor_locals;        /* Hash: the box's ractor-local storage in ractors it did not make, or Qnil */

    /* The current run (B5): an eval, load or require called from outside the box, and everything it starts. */
    int stop_reason;            /* enum rb_box_stop_reason */
    double cpu_used;            /* CPU seconds of the run's threads that have ended */
    size_t allocated;           /* bytes the run's threads allocated */
    VALUE journal_seen;         /* Hash: project paths journaled in the current run (the outermost box's), or Qnil */
    unsigned long journal_seq;  /* number of the next journal entry */
};
enum rb_box_stop_reason { RB_BOX_RUNNING, RB_BOX_STOPPED, RB_BOX_OUT_OF_CPU, RB_BOX_OUT_OF_MEMORY };
typedef struct rb_box_struct rb_box_t;

struct rb_box_gem_flags {
    bool gem;
    bool error_highlight;
    bool did_you_mean;
    bool syntax_suggest;
};
typedef struct rb_box_gem_flags rb_box_gem_flags_t;

#define BOX_OBJ_P(obj) (rb_obj_class(obj) == rb_cBox)

#define BOX_MASTER_P(box) (box && !box->is_root && !box->is_user)
#define BOX_MUTABLE_P(box) (box && (box->is_root || box->is_user))
#define BOX_ROOT_P(box) (box && box->is_root)
#define BOX_USER_P(box) (box && box->is_user)
#define BOX_OPTIONAL_P(box) (box && box->is_optional)
#define BOX_MAIN_P(box) (box && box->is_user && !box->is_optional)
#define BOX_RESTRICTED_P(box) (box && box->is_restricted)

#define BOX_METHOD_DEFINITION(mdef) (mdef ? mdef->ns : NULL)
#define BOX_METHOD_ENTRY(me) (me ? BOX_METHOD_DEFINITION(me->def) : NULL)
#define BOX_CC(cc) (cc ? BOX_METHOD_ENTRY(cc->cme_) : NULL)
#define BOX_CC_ENTRIES(ccs) (ccs ? BOX_METHOD_ENTRY(ccs->cme) : NULL)

RUBY_EXTERN bool ruby_box_enabled;
RUBY_EXTERN bool ruby_box_init_done;
RUBY_EXTERN bool ruby_box_crashed;

static inline bool
rb_box_available(void)
{
    return ruby_box_enabled;
}

const rb_box_t * rb_master_box(void);
const rb_box_t * rb_root_box(void);
const rb_box_t * rb_main_box(void);
const rb_box_t * rb_current_box(void);
const rb_box_t * rb_loading_box(void);
const rb_box_t * rb_current_box_in_crash_report(void);

void rb_box_entry_mark(void *);
void rb_box_gc_update_references(void *ptr);

rb_box_t * rb_get_box_t(VALUE ns);
VALUE rb_get_box_object(rb_box_t *ns);

VALUE rb_box_local_extension(VALUE box, VALUE fname, VALUE path, VALUE *cleanup);
void rb_box_cleanup_local_extension(VALUE cleanup);
void rb_box_defer_unload_local_extension(void *handle);
void rb_box_unload_local_extensions(void);

/*
 * Authority. The restricting box is the innermost restricted box with a frame on the current stack (stack
 * inspection): builtin methods, C functions and main-box code called from a restricted box all act with its
 * authority. NULL when no restricted box is on the stack, which is the only case while none was ever created.
 */
RUBY_EXTERN bool ruby_box_restricted_exist;
const rb_box_t *rb_box_restricting(void);
bool rb_box_reachable_p(const rb_box_t *from, const rb_box_t *target);
NORETURN(void rb_box_deny(const char *what));
static inline void
rb_box_check(const char *what)
{
    if (ruby_box_restricted_exist && rb_box_restricting()) rb_box_deny(what);
}
void rb_box_check_jit(void);
/* The restricted box whose authority the caller has, or NULL; cheap while no restricted box exists. */
static inline const rb_box_t *
rb_box_gated(void)
{
    return ruby_box_restricted_exist ? rb_box_restricting() : NULL;
}
VALUE rb_box_main_thread(const rb_box_t *box);
VALUE rb_box_ractor_locals(const rb_box_t *box);
VALUE rb_ractor_box_locals(void);                       /* ractor.c: that table for the current ractor, or Qnil */
VALUE rb_box_thread_create(VALUE (*fn)(void *), void *arg, const rb_box_t *box);

/*
 * System gates (B4). In a restricted box a path is relative to its project; reads reach the project and the Ruby
 * install, writes only the project outside .git/. Paths are opened with openat2(RESOLVE_BENEATH) from the root's
 * descriptor, so no "..", link or race leads out. Each returns -1 and sets errno when the path is out of reach.
 */
int rb_box_open(const rb_box_t *box, VALUE path, int flags, mode_t mode);
int rb_box_open_to_change(const rb_box_t *box, VALUE path);
int rb_box_parent(const rb_box_t *box, VALUE path, bool write, VALUE *leaf);
/* Runs op(dirfd, leaf, arg) on the parent directory of path, opened beneath its root; -1 with errno on failure. */
int rb_box_at(const rb_box_t *box, VALUE path, bool write, int (*op)(int dirfd, const char *leaf, void *arg), void *arg);
int rb_box_stat(const rb_box_t *box, VALUE path, struct stat *st, bool follow);
int rb_box_access(const rb_box_t *box, VALUE path, int mode, bool effective);
/* ruby_getcwd(), except that a restricted box's working directory is its project. */
char *rb_box_getcwd(void);

/* B6: the box of the code that called the current builtin, skipping C frames and builtins written in Ruby. */
const rb_box_t *rb_box_of_caller(void);
/* Runs func(arg1, arg2) with box as the current box, so constants resolve there; NULL or the current box: direct. */
struct rb_iseq_struct;
void rb_iseq_bind_box(const struct rb_iseq_struct *iseq, const rb_box_t *box); /* iseq.c */
VALUE rb_box_call_in(const rb_box_t *box, VALUE (*func)(VALUE, VALUE), VALUE arg1, VALUE arg2);

/* B3: a deep copy of plain data, for what crosses into or out of a restricted box; TypeError for anything else. */
VALUE rb_box_copy(VALUE obj); /* ractor.c */

/* B7: Ruby::Box::Image helpers (proc.c). */
VALUE rb_box_image_env_levels(VALUE self, VALUE binding);
VALUE rb_box_image_method_info(VALUE self, VALUE method);
VALUE rb_box_image_node_id(VALUE self, VALUE iseq);
VALUE rb_box_image_proc_nesting(VALUE self, VALUE proc);
/* Code compiled with a restricted box's authority keeps its source lines, for the box image. */
bool rb_keep_script_lines_p(void);
extern int ruby_box_compiling_restricted; /* vm.c: Ruby::Box#eval compiling for a restricted box */

/* Budgets and stopping (B5). */
void rb_box_charge_alloc(size_t bytes, bool may_raise);
void rb_box_stop_threads(const rb_box_t *box);          /* thread.c: ends the threads box and its children own */
double rb_box_threads_cpu(const rb_box_t *box);         /* thread.c: CPU seconds of those threads still alive */
bool rb_box_path_reachable_p(const rb_box_t *box, VALUE path, bool write);
/* Raises SecurityError unless a restricted box may load path ('r' Ruby, 's' extension): the standard library and,
 * for Ruby, the project's .rax/ directory; extensions only from an allowlist. */
bool rb_static_ext_p(const char *feature);
void rb_box_check_load(const rb_box_t *box, VALUE path, int type);

RUBY_SYMBOL_EXPORT_BEGIN
/* For extensions: raises SecurityError when called with the authority of a restricted box. */
void rb_box_check_capability(const char *what);
RUBY_SYMBOL_EXPORT_END

void rb_initialize_mandatory_boxes(void);
void rb_box_init_done(void);
void rb_box_set_gem_flags(rb_box_gem_flags_t *);
#endif /* INTERNAL_BOX_H */
