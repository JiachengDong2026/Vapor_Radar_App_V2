# Board parameter storage (NV ABI 1.1)

After POR the FPGA reads U2 over the existing STARTUPE3 bridge. Two 64 KiB sectors at `0x01FC0000` and `0x01FD0000` hold successive last-applied records. `0x01FE0000` and `0x01FF0000` hold the user defaults. Each slot uses its first 1024 bytes. The maintenance image writer retains its existing upper bound of `0x01680000`. Before first physical installation, back up and confirm ownership of the four parameter sectors on the target board.

Each record contains the fixed schema in `nv_parameter_map.vh`, a group bitmap, schema signature, wrapping generation and CRC32. The newest intact last-applied record wins, followed by the newest intact user default and finally the bitstream reset state. The writer checks JEDEC identity, writes the opposite slot and verifies the entire record before reporting success. Identical last-applied settings do not cause another erase. Configuration edits reach Flash only after a successful application transaction requests the checkpoint. USB register read or parameter editing alone leaves Flash untouched.

| Register | Meaning |
|---|---|
| `A100` | Read-only signature `4E560101` |
| `A104` | Busy bit 0, boot in progress bit 2, most recent failure bit 3, boot source bits 5:4 (0 factory, 1 last, 2 user default), failing map index bits 23:16 |
| `A108` | Read completion generation. Write `(groups << 4) + 1` to save the indicated applied groups, 2 to copy the current checkpoint into user defaults, or 3 to restore user defaults while idle and save them as last-applied. Wait for generation to advance by one and check status. |

Group bits 0–4 cover shared ADC, both WMS/DAC channels, DLIA0, DLIA1, and common board settings. Bits 5–11 cover FPGA-side sensor configuration for sources `40`–`46`. The register map is an allowlist. Replay leaves acquisition, DAC enables, motor motion, UART commands and external temperature writes under operator control. The ADC must report idle and initialized before its commit. The BMP390 takes its shadow settings on its next enable. SOS restore loads the order, design rate, cutoff and the complete coefficient bank before commit.

`tb_nv_parameters` uses the real register crossbar, ADC model and DLIA RTL with a persistent SPI NOR pin model. `tb_nv_flash_records` cuts programming short and corrupts independent records. The simulation never opens a hardware server.
