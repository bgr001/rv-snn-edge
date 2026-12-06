ENTRY(_start)

MEMORY {
  L2_PRI  (rwx) : ORIGIN = 0x1C000000, LENGTH = 64K
  L2_INTL (rwx) : ORIGIN = 0x1C010000, LENGTH = 256K
}

SECTIONS {
  .start 0x1C000000 : {
    *(.text.start)
  } > L2_PRI

  .vectors 0x1C000100 : {
    KEEP(*(.vectors))
  } > L2_PRI

  .text 0x1C000180 : {
    *(.text*)
    *(.rodata*)
  } > L2_PRI

  .data : {
    *(.data*)
  } > L2_PRI

  .bss (NOLOAD) : {
    __bss_start = .;
    *(.bss*)
    *(COMMON)
    __bss_end = .;
  } > L2_PRI

  .l2_intl_ro : {
    *(.l2_intl_ro*)
  } > L2_INTL

  .l2_intl_bss (NOLOAD) : {
    *(.l2_intl_bss*)
  } > L2_INTL

  _stack_top = ORIGIN(L2_PRI) + LENGTH(L2_PRI) - 16;
}
