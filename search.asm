;
; search.asm - bsearch_asm, a recursive binary search callable from C.
;
; This is your starting point: it assembles and links as-is, so the build
; works before you write any code. Right now it always returns 0, which
; makes the benchmark report a match at index 0 for any key. Your job is to
; replace that with the search described below.
;
; The contract, from bench.c:
;
;       int key                    [ebp+16]
;       int n                      [ebp+12]
;       int *arr                   [ebp+8]
;
; Return the index of key in the sorted array, or -1 if it is absent.
; Preserve ebx/esi/edi/ebp, return in eax, and obey cdecl for the outer
; routine (the internal recursive one may use any convention you document).
;
; Requirements from the manual:
;
;   * Recursive.
;   * Compute the midpoint as lo + (hi - lo) / 2, never (lo + hi) / 2.
;     The sum can overflow 32 bits on large arrays. The difference cannot.
;     This exact bug lived in the Java standard library for nine years.
;   * An absent key returns -1.
;   * An empty array and a single-element array must behave.
;   * No calls into the C standard library.
;
; The manual's pseudocode:
;
;   bsearch(arr, lo, hi, key):
;       if lo > hi: return -1
;       mid = lo + (hi - lo) / 2
;       if arr[mid] == key: return mid
;       if arr[mid] < key:  return bsearch(arr, mid + 1, hi, key)
;       else:               return bsearch(arr, lo, mid - 1, key)
;

; Windows C puts a leading underscore on every exported name. Linux C does
; not. The Makefile passes -d ELF_TYPE on Linux. This block then respells
; the names below to match. asm_io.inc does the same for _asm_main in the
; bootcamp blocks. Leave this block alone.
%ifdef ELF_TYPE
  %define _bsearch_asm bsearch_asm
  section .note.GNU-stack noalloc noexec nowrite progbits
%endif

segment .text
        global  _bsearch_asm
_bsearch_asm:
        enter   0,0
        ; The public interface uses the half-open count n; the helper uses
        ; inclusive bounds [lo, hi].
        mov     eax, [ebp+12]
        dec     eax
        push    dword [ebp+16]       ; key
        push    eax                  ; hi = n - 1
        push    dword 0              ; lo
        push    dword [ebp+8]        ; arr
        call    bsearch_recursive
        add     esp, 16
        leave
        ret

; bsearch_recursive(arr, lo, hi, key), with arguments at ebp+8 through
; ebp+20. Each recursive invocation owns its saved registers and arguments.
bsearch_recursive:
        enter   0,0
        push    ebx
        push    esi
        push    edi

        mov     esi, [ebp+8]         ; arr
        mov     ebx, [ebp+12]        ; lo
        mov     edi, [ebp+16]        ; hi

        cmp     ebx, edi
        jg      .not_found

        ; hi - lo is nonnegative within this branch, so halve it before
        ; adding lo; unlike (lo + hi) / 2, this avoids overflowing the sum.
        mov     eax, edi
        sub     eax, ebx
        shr     eax, 1
        add     eax, ebx             ; mid

        mov     edx, [esi+eax*4]
        cmp     edx, [ebp+20]        ; signed integer comparison
        je      .found
        jl      .search_upper

        ; arr[mid] > key: search [lo, mid - 1].
        dec     eax
        push    dword [ebp+20]       ; key
        push    eax                  ; hi = mid - 1
        push    ebx                  ; lo
        push    esi                  ; arr
        call    bsearch_recursive
        add     esp, 16
        jmp     .return

.search_upper:
        ; arr[mid] < key: search [mid + 1, hi].
        inc     eax
        push    dword [ebp+20]       ; key
        push    edi                  ; hi
        push    eax                  ; lo = mid + 1
        push    esi                  ; arr
        call    bsearch_recursive
        add     esp, 16
        jmp     .return

.found:
        ; eax already contains mid.
        jmp     .return

.not_found:
        mov     eax, -1

.return:
        pop     edi
        pop     esi
        pop     ebx
        leave
        ret
