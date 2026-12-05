# WMS numerical definition and golden model

Let signed Q1.31 values represent integer/2^31. Valid range is [-1,1-2^-31]. Saw and sine phase are unsigned U32 fractions of one turn. The saw integer is signed(phase XOR 0x80000000), equivalent to the frozen modulo subtraction definition.

For system clock F, request R and frequency f in millihertz:

```
P = ceil(F / R)
ACT = floor(F / P)
D = F * 1000
(Q, B) = divmod(f * P * 2^32, D)
phase_unwrapped(n) = initial_phase + floor((seed + n * f * P * 2^32) / D)
```

WMS v1.4 prepares Q and B once at commit. Each subsequent issued sample adds Q and the carry from `(residue + B) / D`, retaining `(residue + B) mod D`. The first sample has index zero. The saw uses seed 0 so a wrap marks the first DAC grid point at or after the true cycle boundary. The sine uses seed D/2, giving nearest-U32 phase. The saw phase error is less than one U32 unit and the sine error is at most half a unit at every scheduled point, for the entire uninterrupted run at the nominal clock frequency. A zero sine frequency produces DC. Nyquist is checked against P/F, including when ACT truncates.

The sine residue travels with its phase through phase-preserving starts/commits and resets along with its accumulator when the configured mode requests a reset. A normal saw wrap does not reset the sine. An integral number of sine periods per scan repeats at coincident scan boundaries on the DAC grid. A fractional ratio advances by its true fractional cycle per ideal scan. The reference on each ADC capture uses the WMS phase tag in DLIA WMS-reference mode. Timing of the physical DAC/ADC and the analogue transfer function are separate from the phase-word error. In UTC (PPS-disciplined) mode the scan uses the external servo step after lock. The carrier continues on the local DAC time base. The original free-running DLIA oscillator has its own time base when explicitly selected.

The 4096-entry ROM uses phase[31:20]; lower 20 bits are truncated. Entries are round-to-nearest sine*2^31, clamped to signed range. Quadrant values are 0, 0x7FFFFFFF, 0, 0x80000000. Phase quantization is below one LUT bin (2*pi/4096 rad); worst sine amplitude error from phase truncation is bounded by that angle plus half a Q31 LSB. This is a finite-resolution LUT, not an interpolated high-SFDR claim.

Each multiply is signed 32x32 into 64 bits. Round back with `(product + 2^30) >>> 31`; ties go toward positive infinity for either sign. Both rounded terms and offset are sign-extended to 66 bits before adding. Sum clips to [-2147483648,2147483647]; each clipped output increments SAT_COUNT once. Neither products nor sum are allowed to wrap into a false in-range result.

The independent Python oracle in `fpga/sim/wms_dac/generate_fractional.py` regenerates the 700 mixed noncardinal DAC/phase/cycle vectors directly from the sample index. `tb_wms_rational_frequency` checks the two phase trajectories and wrap counts against closed-form integer division at multiple rates, including sub-U32-step frequencies, DC, fractional scan ratios, and Nyquist.
