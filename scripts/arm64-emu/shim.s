// Blaise Canvas UI
// Copyright (c) 2026 Graeme Geldenhuys
// SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
//
// Stand-ins for the Darwin pieces of the Blaise RTL, so macos-arm64 code
// runs on Linux aarch64, including thread variables (a Darwin
// TLV descriptor is {thunk, key, offset}; the thunk returns the address).
// macho2elf.py stores each variable's size in the key slot and darwin.c gives
// every thread its own copy.
	.text
	.globl __tlv_bootstrap
__tlv_bootstrap:
	// Darwin's thunk keeps every register but x0: save the rest around C.
	stp x29, x30, [sp, #-256]!
	mov x29, sp
	stp x1, x2, [sp, #16]
	stp x3, x4, [sp, #32]
	stp x5, x6, [sp, #48]
	stp x7, x8, [sp, #64]
	stp x9, x10, [sp, #80]
	stp x11, x12, [sp, #96]
	stp x13, x14, [sp, #112]
	stp x15, x16, [sp, #128]
	stp x17, x18, [sp, #144]
	stp q0, q1, [sp, #160]
	stp q2, q3, [sp, #192]
	stp q4, q5, [sp, #224]
	sub sp, sp, #64
	stp q6, q7, [sp]
	stp q16, q17, [sp, #32]
	bl emu_tlv_get
	ldp q6, q7, [sp]
	ldp q16, q17, [sp, #32]
	add sp, sp, #64
	ldp x1, x2, [sp, #16]
	ldp x3, x4, [sp, #32]
	ldp x5, x6, [sp, #48]
	ldp x7, x8, [sp, #64]
	ldp x9, x10, [sp, #80]
	ldp x11, x12, [sp, #96]
	ldp x13, x14, [sp, #112]
	ldp x15, x16, [sp, #128]
	ldp x17, x18, [sp, #144]
	ldp q0, q1, [sp, #160]
	ldp q2, q3, [sp, #192]
	ldp q4, q5, [sp, #224]
	ldp x29, x30, [sp], #256
	ret
	.globl __BlaisePlatformInit
__BlaisePlatformInit:
	b _AssignLayoutLinux
	.globl __MapAnonFlag
__MapAnonFlag:
	mov w0, #0x20
	ret
	.globl __BlaiseThreadAtExit
__BlaiseThreadAtExit:
	mov w0, #0
	ret
	.globl ___getdirentries64
___getdirentries64:
	b __getdirentries64
// Linux values of the layout constants (rtl.platform.layout.linux).
	.globl __ClockMonotonicId
__ClockMonotonicId:
	mov w0, #0x1
	ret
	.globl __SolSocket
__SolSocket:
	mov w0, #0x1
	ret
	.globl __SoReuseAddr
__SoReuseAddr:
	mov w0, #0x2
	ret
	.globl __SoReusePort
__SoReusePort:
	mov w0, #0xf
	ret
	.globl __SoError
__SoError:
	mov w0, #0x4
	ret
	.globl __MsgNoSignal
__MsgNoSignal:
	mov w0, #0x4000
	ret
	.globl __ONonBlock
__ONonBlock:
	mov w0, #0x800
	ret
	.globl __SockNonBlock
__SockNonBlock:
	mov w0, #0x800
	ret
	.globl __SoNoSigPipe
__SoNoSigPipe:
	mov w0, #0x0
	ret
