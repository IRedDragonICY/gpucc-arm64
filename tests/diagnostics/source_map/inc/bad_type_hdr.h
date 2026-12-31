/* Header containing a deliberate type error on line 6 */
#ifndef BAD_TYPE_HDR_H
#define BAD_TYPE_HDR_H

static int bad_hdr_deref(int x) {
    return *x;
}

#endif
