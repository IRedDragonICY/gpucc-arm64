// FLAGS: -std=c23
// C23 __has_c_attribute for standard attributes and unknown attribute returning 0.

#ifndef __has_c_attribute
#error "Expected __has_c_attribute to be defined in C23"
#endif

#if !__has_c_attribute(maybe_unused)
#error "Expected __has_c_attribute(maybe_unused) != 0"
#endif

#if !__has_c_attribute(nodiscard)
#error "Expected __has_c_attribute(nodiscard) != 0"
#endif

#if !__has_c_attribute(deprecated)
#error "Expected __has_c_attribute(deprecated) != 0"
#endif

#if !__has_c_attribute(fallthrough)
#error "Expected __has_c_attribute(fallthrough) != 0"
#endif

#if !__has_c_attribute(noreturn)
#error "Expected __has_c_attribute(noreturn) != 0"
#endif

#if __has_c_attribute(nonexistent_gpucc_attribute_xyz) != 0
#error "Unknown attribute must evaluate to 0"
#endif

int main(void) {
    int score = 0;
#if __has_c_attribute(maybe_unused) >= 201904L
    score += 1;
#endif
#if __has_c_attribute(nodiscard) >= 202003L
    score += 1;
#endif
#if __has_c_attribute(fallthrough) >= 201904L
    score += 1;
#endif
    return score == 3 ? 0 : 1;
}
