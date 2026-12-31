// CATEGORY: declarations
struct Incomplete;
struct S {
    struct Incomplete m; // expected-error@:23 {{incomplete type}}
};
