// The C runtime's entry point, linked against the oldest ARM soft-float glibc symbols.
__asm__(".symver __libc_start_main,__libc_start_main@GLIBC_2.4\n"
        ".text\n.arm\n.global _start\n.type _start,%function\n"
        "_start:\n"
        " mov fp,#0\n mov lr,#0\n pop {r1}\n mov r2,sp\n push {r2}\n push {r0}\n"
        " mov r12,#0\n push {r12}\n ldr r0,=main\n mov r3,#0\n bl __libc_start_main\n bl abort\n");
