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

library IEEE;
use IEEE.std_logic_1164.all;
use work.riscv_rsdp_pkg.all;

entity crc6_itu is
generic (
	gInit : STD_LOGIC_VECTOR(5 downto 0)
);
port (
	iClk         :  in STD_LOGIC;

	iClear       :  in STD_LOGIC;
	iValid       :  in STD_LOGIC;
	iData        :  in STD_LOGIC;
	oCrcBit      : out STD_LOGIC;
	oCrcNextBit  : out STD_LOGIC
);
end entity;

architecture rtl of crc6_itu is

-- ITU CRC-6 poly: x^6 + x^5 + 1
constant cPoly  : tCrc := "110000";
signal rCrc     : tCrc;
signal wNext    : tCrc;

begin
	pNextCrc: process(iData, iValid, rCrc)
		variable vXor     : STD_LOGIC;
		variable vShifted : STD_LOGIC_VECTOR(cPoly'high downto cPoly'low);
		variable vNext    : STD_LOGIC_VECTOR(cPoly'high downto cPoly'low);
	begin
		vXor := (iData xor rCrc(0)) and iValid;
		vShifted(cPoly'high-1 downto 0) := rCrc(cPoly'high downto 1);
		vShifted(cPoly'high)            := '0';
		for i in cPoly'range loop
			vNext(i) := vShifted(i) xor (vXor and cPoly(i));
		end loop;
		wNext <= vNext;
	end process;
	oCrcBit      <= not rCrc(0);
	oCrcNextBit  <= not rCrc(1);

	process(iClk)
	begin
		if rising_edge(iClk) then
			rCrc <= wNext;
			if iClear = '1' then
				rCrc <= gInit;
			end if;
		end if;
	end process;
end architecture;
