;redcode-94
;name Imp
;author Core War project
;origin ICWS '94 adaptation of Imp from A. K. Dewdney's May 1984 column.
;strategy Copies itself one cell ahead, forever. The simplest living warrior.

        ORG imp
imp     MOV.I   $0, $1          ; copy this whole cell into the next one
        END
