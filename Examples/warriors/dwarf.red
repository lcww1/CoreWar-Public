;redcode-94
;name Dwarf
;author Core War project
;origin Based on Dwarf in A. K. Dewdney's May 1984 column. This version steps by four.
;strategy Bombs every 4th cell with DAT while sitting safely between the hits.
;assert CORESIZE % 4 == 0

        ORG start
start   ADD.AB  #4, $3          ; advance the bomb pointer (b-field of the DAT)
        MOV.I   $2, @2          ; drop a copy of the DAT where the pointer aims
        JMP     $-2             ; loop forever
        DAT     #0, #0          ; the bomb (and the pointer, in its b-field)
        END
