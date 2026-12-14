-- The MIT License
--
-- Copyright (c) 2026 Lauterbach GmbH, Ingo Rohloff
--
-- Permission is hereby granted, free of charge,
-- to any person obtaining a copy of this software and
-- associated documentation files (the "Software"), to
-- deal in the Software without restriction, including
-- without limitation the rights to use, copy, modify,
-- merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom
-- the Software is furnished to do so,
-- subject to the following conditions:
--
-- The above copyright notice and this permission notice
-- shall be included in all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
-- EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
-- OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
-- IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR
-- ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
-- TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
-- SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
--

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_rsdp_pkg;

-- Example UUID provider that assumes a parallel constant input in the right
-- format. Demonstrates the serial protocol used by riscv_rsdp_transport,
-- though it will likely need to be adapted to the actual available UUID
-- source.
--
-- Interface Protocol:
--    iUuidRst asserted: reset UUID machine
--    iUuidEna asserted: provide next (or first) bit of UUID
-- Detail:
-- After a reset the oUuidD input is interpreted as undefined/dont-care.
-- The FIRST asserted iUuidEna triggers to provide the FIRST bit of the UUID.
entity riscv_rsdp_uuid_provider is
	port (
		-- Asynchronous reset
		iRst:         in  std_logic;

		-- Parallel input; Assumed to be constant, at least while the RSDP
		-- transport uses it.
		iUuid:        in  riscv_rsdp_pkg.tUuid;

		-- Interface to riscv_rsdp_transport, clocked by the RCLK signal.
		iRsdpClk:     in  std_logic;
		iUuidRst:     in  std_logic;
		iUuidEna:     in  std_logic;
		oUuidD:       out std_logic
	);
end entity;

architecture behavioral of riscv_rsdp_uuid_provider is
	type tState is record
		cnt:             unsigned(6 downto 0);
		d:               std_logic;
	end record;

	constant cStateInitial: tState := (
		cnt              => (others => '0'),
		d                => '0'
	);

	signal rState: tState := cStateInitial;
	signal wState: tState;

	signal wUuidTransmission: riscv_rsdp_pkg.tUuidTransmission;

begin
	wUuidTransmission <= riscv_rsdp_pkg.fUuidToTransmissionOrder(iUuid);

	pCombinatorial: process(rState, wUuidTransmission, iUuidRst, iUuidEna)
	begin
		wState <= rState;

		if iUuidRst = '1' then
			wState.cnt <= (others => '0');
			wState.d <= '0'; -- don't care
		elsif iUuidEna = '1' then
			wState.cnt <= rState.cnt + 1;
			wState.d <= wUuidTransmission(to_integer(rState.cnt));
		end if;

		oUuidD <= rState.d;
	end process;

	pSequential: process(iRst, iRsdpClk)
	begin
		if iRst = '1' then
			rState <= cStateInitial;
		elsif rising_edge(iRsdpClk) then
			rState <= wState;
		end if;
	end process;
end architecture;
