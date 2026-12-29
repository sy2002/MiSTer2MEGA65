; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Simple Linked List
;
; Doubly linked (NEXT and PREV), and a node header has only three words.
; A sorted list is built in two steps: SLL$APPEND appends the elements in the
; order in which they come (fast), then SLL$SORT sorts the whole list with a
; mergesort. This is much faster for large directories than a sorted insert
; (issues #134 and #228 of C64MEGA65).
;
; done by sy2002 in 2022 - 2026 and licensed under GPL v3
; ****************************************************************************


; Simple Linked List: Record Layout

SLL$NEXT        .EQU    0x0000                  ; pointer: next element
SLL$PREV        .EQU    0x0001                  ; pointer: previous element
SLL$DATA_SIZE   .EQU    0x0002                  ; amount of data (words)
SLL$DATA        .EQU    0x0003                  ; pointer: data

SLL$OVRHD_SIZE  .EQU    0x0003                  ; size of the structural
                                                ; overhead other than data

; ----------------------------------------------------------------------------
; Find n elements after or before the given point in the list
; Input:
;   R8: Pointer to any element of the linked list
;   R9: -1: iterate backward  1: iterate forward
;  R10: Amount of elements to iterate
; Output:
;  R11: Target element (result of iteration) or 0, if we iterated too far
;  R12: Signed amount of iterated elements
; ----------------------------------------------------------------------------

SLL$ITERATE     INCRB

                XOR     R12, R12

                ; if either the pointer is zero or the iteration mode is
                ; invalid or the iteration amount is zero, return
                CMP     0, R8                   ; input ptr zero?
                RBRA    _SLLIT_RETORG, Z        ; yes: return original (zero)
                CMP     0, R9                   ; iteration amount zero?
                RBRA    _SLLIT_RETORG, Z        ; yes: return original
                CMP     0, R10                  ; nothing to iterate?
                RBRA    _SLLIT_RETORG, Z        ; yes: return original
                CMP     -1, R9                  ; valid R9 (-1)?
                RBRA    _SLLIT_PREV, Z          ; yes: remember and start
                CMP     1, R9                   ; another valid R9 (1)?
                RBRA    _SLLIT_NEXT, Z          ; yes: remember and start
                RBRA    _SLLIT_RET0, 1          ; no: return 0

                ; R7: depending on if we are iterating forward or backward:
                ; contains the address to be added to the SLL element to
                ; extract either the NEXT or the PREV pointer
_SLLIT_PREV     MOVE    SLL$PREV, R7            ; -1: iterate backward
                RBRA    _SLLIT_START, 1
_SLLIT_NEXT     MOVE    SLL$NEXT, R7            ; +1: iterate forward

                ; iterate through the list by the given amount
                ; return 0 in case we cross boundaries
_SLLIT_START    MOVE    R8, R0                  ; R0: iteration pointer
                MOVE    R10, R1                 ; R1: amount of iterations

_SLLIT_ITERATE  ADD     R9, R12                 ; count one more iteration
                ADD     R7, R0                  ; ptr. to next/prev element
                MOVE    @R0, R0                 ; try to go to next element
                RBRA    _SLLIT_RET0, Z          ; no next element? return 0!
                SUB     1, R1                   ; one less iteration
                RBRA    _SLLIT_ITERATE, !Z

                MOVE    R0, R11                 ; return target element
                RBRA    _SLLIT_RET, 1

_SLLIT_RETORG   MOVE    R8, R11                 ; return the original R8
                RBRA    _SLLIT_RET, 1
_SLLIT_RET0     XOR     R11, R11                ; return zero
_SLLIT_RET      DECRB
                RET

; ----------------------------------------------------------------------------
; Find last element and count the amount of elements
; Input:
;   R8: Pointer to head of linked list
; Output:
;   R9: Pointer to last element
;  R10: Amount of elements
; ----------------------------------------------------------------------------

SLL$LASTNCOUNT  INCRB

                MOVE    R8, R9                  ; R9: pointer to last element
                XOR     R10, R10                ; R10: amount of elements

                CMP     0, R8                   ; head is null
                RBRA    _SLLLNC_RET, Z

_SLLLNC_LOOP    ADD     1, R10                  ; one more element
                MOVE    R9, R0                  ; remember element
                ADD     SLL$NEXT, R9            ; next element available?
                MOVE    @R9, R9
                RBRA    _SLLLNC_RETELM, Z       ; no: return
                RBRA    _SLLLNC_LOOP, 1         ; yes: next element

_SLLLNC_RETELM  MOVE    R0, R9                  ; return last element
_SLLLNC_RET     DECRB
                RET

; ----------------------------------------------------------------------------
; Append an element at the end of the list
;
; The tail of the list is remembered in _SLL_TAIL (see end of this file), so
; only one list can be built at a time. A new list starts with R8 = 0: the
; first element becomes head and tail. PREV is not set here, SLL$SORT does
; it. So you can iterate backward only after SLL$SORT ran.
;
; Input
;   R8: Pointer to head of linked list, zero if this is the first element
;   R9: Pointer to new element
;  R10: Pointer to an optional FILTER function that returns 0, if the current
;       element is OK and shall be inserted and 1, if the current element
;       shall be filtered, i.e. not inserted. R8 contains the element-pointer
;       and R8 is also used as return value, i.e. R8 is overwritten.
;       Zero if no filter is to be applied.
;
; Output:
;   R8: (New) head of linked list
; ----------------------------------------------------------------------------

SLL$APPEND      INCRB
                MOVE    R9, R0                  ; preserve R9 of the caller
                MOVE    R10, R1                 ; preserve R10 of the caller
                MOVE    R11, R2                 ; preserve R11 of the caller
                INCRB

                MOVE    R8, R0                  ; R0: current head
                MOVE    R9, R1                  ; R1: new element
                MOVE    R10, R2                 ; R2: filter func. or 0

                ; apply filter if one was supplied
                CMP     0, R2                   ; filter function provided?
                RBRA    _SLLAP_NOFILT, Z        ; no: continue
                MOVE    R1, R8                  ; R8: element ptr (filter API)
                ASUB    R2, 1                   ; call filter
                CMP     1, R8                   ; filter rejected?
                RBRA    _SLLAP_REJECT, Z        ; yes: do not append

                ; the new node will become the new tail; clear its NEXT
_SLLAP_NOFILT   MOVE    R1, R3                  ; R3: &new.NEXT
                ADD     SLL$NEXT, R3
                MOVE    0, @R3

                ; first element of a new list?  (head == 0)
                CMP     0, R0
                RBRA    _SLLAP_FIRST, Z

                ; subsequent append: hook onto the current tail
                MOVE    _SLL_TAIL, R3           ; R3: &_SLL_TAIL
                MOVE    @R3, R4                 ; R4: current tail
                ADD     SLL$NEXT, R4            ; R4: &tail.NEXT
                MOVE    R1, @R4                 ; tail.NEXT = new
                MOVE    R1, @R3                 ; _SLL_TAIL = new
                MOVE    R0, R8                  ; return unchanged head
                RBRA    _SLLAP_RET, 1

                ; first element: new node is both head and tail
_SLLAP_FIRST    MOVE    R1, R8                  ; new head
                MOVE    _SLL_TAIL, R3
                MOVE    R1, @R3                 ; _SLL_TAIL = new
                RBRA    _SLLAP_RET, 1

                ; filter rejected the element: keep head, do nothing else
_SLLAP_REJECT   MOVE    R0, R8

_SLLAP_RET      DECRB
                MOVE    R0, R9                  ; restore R9, R10, R11
                MOVE    R1, R10
                MOVE    R2, R11
                DECRB
                RET

; ----------------------------------------------------------------------------
; Sort the list
;
; Bottom-up mergesort that only follows SLL$NEXT (Knuth TAOCP Vol 3 section
; 5.2.4, or the write-up by Simon Tatham at
; https://www.chiark.greenend.org.uk/~sgtatham/algorithms/listsort.html).
; A last pass along the sorted list sets the SLL$PREV pointers. At the end
; _SLL_TAIL is cleared, so that the next SLL$APPEND starts a new list.
;
; The sort is not stable: elements that compare as equal can change their order.
; If the COMPARE function contradicts itself, as _DIRBR_COMPARE does when it
; meets names that are numbers and other names, then the order of these elements
; depends on the order in which they were appended.
;
; Input
;   R8: Pointer to head of linked list, zero if list is empty
;   R9: Pointer to a COMPARE function: R8 = S0, R9 = S1, returns in R10:
;       negative if S0 < S1, zero if equal, positive if S0 > S1. It needs to
;       preserve R8, R9 and R11 (_DIRBR_COMPARE in dirbrowse.asm does).
;
; Output:
;   R8: New head of sorted list; R9, R10 and R11 stay unmodified
;
; The run length doubles in an unsigned 16-bit word, so the list must not
; have more than 32767 elements (the file browser heap holds far fewer).
; ----------------------------------------------------------------------------

SLL$SORT        INCRB
                ; bank+1: caller-save and outer-pass scalars
                ;   R0 = saved R10 of the caller
                ;   R1 = saved R11 of the caller
                ;   R2 = insize
                ;   R3 = nmerges
                ;   R4 = saved R9 of the caller
                MOVE    R10, R0
                MOVE    R11, R1
                MOVE    R9,  R4

                MOVE    R9, R11                 ; R11: comparator (R11 is..
                                                ; ..not banked, but kept)

                CMP     0, R8                   ; empty list?
                RBRA    _SORT_RET, Z

                MOVE    1, R2                   ; insize = 1

                INCRB
                ; bank+2: inner-loop scratch
                ;   R0 = p (input cursor)
                ;   R1 = out_head (built during pass)
                ;   R2 = out_tail
                ;   R3 = q (second sublist cursor)
                ;   R4 = psize
                ;   R5 = qsize
                ;   R6 = e (element chosen this iteration)
                ;   R7 = scratch (i counter for q-stepping, address temp)

_SORT_PASS      MOVE    R8, R0                  ; p = current pass head
                XOR     R1, R1                  ; out_head = 0
                XOR     R2, R2                  ; out_tail = 0
                DECRB
                XOR     R3, R3                  ; nmerges = 0
                INCRB

_SORT_PAIR      CMP     0, R0                   ; p == NULL?
                RBRA    _SORT_PASSEND, Z

                ; nmerges++ and pick up insize via the shared R8 register
                DECRB
                ADD     1, R3
                MOVE    R2, R8                  ; R8: insize (not banked)
                INCRB

                MOVE    R0, R3                  ; q = p (start of q-walk)
                XOR     R4, R4                  ; psize = 0
                MOVE    R8, R7                  ; R7 = i (count down insize)

_SORT_STEPQ     CMP     0, R3                   ; q == NULL?
                RBRA    _SORT_QREADY, Z
                ADD     1, R4                   ; psize++
                ADD     SLL$NEXT, R3            ; q = q.NEXT
                MOVE    @R3, R3
                SUB     1, R7
                RBRA    _SORT_STEPQ, !Z

_SORT_QREADY    MOVE    R8, R5                  ; qsize = insize

_SORT_MERGE     CMP     0, R4                   ; psize == 0?
                RBRA    _SORT_TRYQ, Z
                CMP     0, R5                   ; qsize == 0?
                RBRA    _SORT_FROMP, Z
                CMP     0, R3                   ; q == NULL?
                RBRA    _SORT_FROMP, Z

                ; both sublists non-empty: call the comparator
                MOVE    R0, R8                  ; S0 = p
                MOVE    R3, R9                  ; S1 = q
                ASUB    R11, 1                  ; R10 = sign of S0 - S1
                CMP     0, R10                  ; R10 < 0?
                RBRA    _SORT_FROMP, V          ; yes: take p
                ; R10 >= 0: take q (names in a directory are unique, so
                ; there are no ties)

_SORT_FROMQ     MOVE    R3, R6                  ; e = q
                ADD     SLL$NEXT, R3            ; q = q.NEXT
                MOVE    @R3, R3
                SUB     1, R5                   ; qsize--
                RBRA    _SORT_LINK, 1

_SORT_TRYQ      ; psize == 0: pick from q if possible, else end the merge
                CMP     0, R5                   ; qsize == 0?
                RBRA    _SORT_MERGEEND, Z
                CMP     0, R3                   ; q == NULL?
                RBRA    _SORT_MERGEEND, Z
                RBRA    _SORT_FROMQ, 1

_SORT_FROMP     MOVE    R0, R6                  ; e = p
                ADD     SLL$NEXT, R0            ; p = p.NEXT
                MOVE    @R0, R0
                SUB     1, R4                   ; psize--

_SORT_LINK      CMP     0, R2                   ; out_tail == NULL?
                RBRA    _SORT_LINKFST, Z
                MOVE    R2, R7                  ; tail.NEXT = e
                ADD     SLL$NEXT, R7
                MOVE    R6, @R7
                RBRA    _SORT_LINKEND, 1
_SORT_LINKFST   MOVE    R6, R1                  ; out_head = e

_SORT_LINKEND   MOVE    R6, R2                  ; out_tail = e
                RBRA    _SORT_MERGE, 1

_SORT_MERGEEND  MOVE    R3, R0                  ; p = q (start of next pair)
                RBRA    _SORT_PAIR, 1

_SORT_PASSEND   ; pass done: end the output list (out_tail still has the
                ; NEXT of its old place) and decide if we need another pass
                CMP     0, R2
                RBRA    _SORT_PNMC, Z           ; never: list is not empty
                MOVE    R2, R7
                ADD     SLL$NEXT, R7
                MOVE    0, @R7                  ; out_tail.NEXT = 0

_SORT_PNMC      MOVE    R1, R8                  ; head for next pass / final

                DECRB
                CMP     1, R3                   ; nmerges == 1?
                RBRA    _SORT_FIX, Z            ; yes: done sorting
                RBRA    _SORT_FIX, V            ; nmerges < 1: never, but done

                ; nmerges >= 2: another pass with doubled run size
                ADD     R2, R2                  ; insize *= 2
                INCRB
                RBRA    _SORT_PASS, 1

_SORT_FIX       ; sorted, R8 is the head: walk the list once forward and
                ; set the SLL$PREV pointers
                INCRB                           ; back to bank+2 for scratch
                XOR     R0, R0                  ; prev = 0
                MOVE    R8, R1                  ; curr = head

_SORT_FIXLOOP   CMP     0, R1                   ; curr == NULL?
                RBRA    _SORT_FIXDONE, Z
                MOVE    R1, R2                  ; &curr.PREV
                ADD     SLL$PREV, R2
                MOVE    R0, @R2                 ; curr.PREV = prev
                MOVE    R1, R0                  ; prev = curr
                ADD     SLL$NEXT, R1            ; curr = curr.NEXT
                MOVE    @R1, R1
                RBRA    _SORT_FIXLOOP, 1

_SORT_FIXDONE   MOVE    _SLL_TAIL, R0           ; clear the tail tracker so
                MOVE    0, @R0                  ; the next build starts fresh
                DECRB                           ; back to bank+1

_SORT_RET       MOVE    R0, R10                 ; restore R10, R11, R9
                MOVE    R1, R11
                MOVE    R4, R9
                DECRB
                RET

; ----------------------------------------------------------------------------
; _SLL_TAIL: one word, the tail of the list under construction
;
; It is not reserved in this file: the Shell includes llist.asm in its ROM
; part, and a .BLOCK here would land in ROM, where every write is lost. It is
; reserved in dirbrowse_vars.asm (RAM part of the Shell) and in the testbeds.
; ----------------------------------------------------------------------------
