# ModelSim 10.5b compatibility note

The supplied compiler log reported an internal compiler error at the DSRAM
model's byte-write statement:

```systemverilog
mem[word_index(wr_addr_q)][8*b +: 8] <= wdata[8*b +: 8];
```

This combines a variable unpacked-array index, a variable part-select, and a
nonblocking assignment. Older ModelSim 10.5b compilers can fail internally on
this expression.

The model now performs a whole-word read/modify/write:
1. Calculate the word index.
2. Read the current 32-bit word.
3. Update selected byte lanes using a fixed `case` on the byte-lane loop index.
4. Schedule one whole-word nonblocking write.

WSTRB semantics are retained: only enabled byte lanes change; disabled lanes
preserve their previous contents. No DUT RTL or testcase intent is changed.
