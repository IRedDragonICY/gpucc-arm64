ENTRY(_start)
SECTIONS {
    . = 0x400000 + SIZEOF_HEADERS;
    .text : { *(.text*) }
    ASSERT(0, "custom script assertion failed")
}
