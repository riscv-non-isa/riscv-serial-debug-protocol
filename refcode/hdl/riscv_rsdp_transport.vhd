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


-- !WARNING! !WARNING! !WARNING! !WARNING! !WARNING!
--
-- This source code implements the **work-in-progress** RISC-V RSDP
-- specification (v0.1.5, 20th Oct 2026).
-- Please note that this specification is **preliminary** and
-- subject to future changes.

library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.riscv_rsdp_pkg.all;

entity riscv_rsdp_transport is
generic (
	-- gAddressWidth: Size of address bits required for DMI access.
	gAddressWidth : NATURAL;
	-- gCrcSupport: Support for ROBUST mode (with CRC6 checks)
	gCrcSupport : BOOLEAN;
	-- gStartInJtag: When set to true starts with oUseJtag set
	gStartInJtag: BOOLEAN;
	gPkgIdVariant: tPkgIdVariant;
	-- For chip internal multi-drop: DTM_ID
	gDTM_ID: STD_LOGIC_VECTOR(15 downto 0);
	-- For chip internal multi-drop: Highest DTM_ID in chip (set to zero for non-primary DTM)
	gDTM_ID_MAX: STD_LOGIC_VECTOR(15 downto 0)
);
port (
	iRst : in STD_LOGIC;

	-- TwoWire interface
	-- Clock
	iRSDP_Clk     :  in STD_LOGIC;
	-- To from ** INPUT/OUTPUT REGISTER(s) ** (!)
	iFrIoreg_Data :  in STD_LOGIC;
	oToIoreg_Drv  : out STD_LOGIC; -- 1 => drive RSDP DATA pin
	oToIoreg_Data : out STD_LOGIC;

	-- oPkgIDMatch: Connect this signal to riscv_rsdp_escape modules,
	-- which use gPkgIdVariant == cPKGID_REPLICA
	oPkgIDMatch : out STD_LOGIC;
	-- iPkgIDMatch: If gPkgIdVariant == cPKGID_REPLICA, then
	-- use oPkgIDMatch of the DTM with gDTM_ID = 0
	iPkgIDMatch : in STD_LOGIC;


	-- Only used if gPkgIdVariant /= cPKGID_REPLICA
	oPkgIdTgl  : out STD_LOGIC;
	iPkgIdTgl  : in STD_LOGIC  := '0';
	iPkgIdData : in tPackageID := (others => '0');

	-- Only provided if gPkgIdVariant == cPKGID_ASSIGN
	oUuidRst  : out STD_LOGIC;
	oUuidEna  : out STD_LOGIC;
	iUuidD    : in STD_LOGIC;

	-- potential multiplexer
	oUseJtag   : out STD_LOGIC;

	-- JTAG like output
	oJtag_Instr: out STD_LOGIC_VECTOR( 4 downto 0); -- Content IR register

	oJtag_CapDR: out STD_LOGIC;                                     -- Capture-DR state
	iJtag_Op   :  in STD_LOGIC_VECTOR( 1 downto 0);                 -- OP bits   (to TDO for DMI access)
	iJtag_Data :  in STD_LOGIC_VECTOR(31 downto 0);                 -- DATA bits (to TDO for DMI/DTMCS access)

	oJtag_UpdDR: out STD_LOGIC;                                     -- Update-DR state
	oJtag_Op   : out STD_LOGIC_VECTOR( 1 downto 0);                 -- OP bits   (from TDI for DMI access)
	oJtag_Addr : out STD_LOGIC_VECTOR(gAddressWidth-1 downto 0);    -- ADDR bits (from TDI for DMI access)
	oJtag_Data : out STD_LOGIC_VECTOR(31 downto 0);                 -- DATA bits (from TDI for DMI/DTMCS access)

	-- INTBUS
	oIntbusMOSI : out tIntbusMOSI;
	iIntbusData :  in tIntbusData
);
end entity;

architecture rtl of riscv_rsdp_transport is

-- If we support ASSIGN/ENUMERATE, riscv_rsdp_transactions needs to reply with
-- CRC6. If riscv_rsdp_transport is elaborated with gCrcSupport = false, then
-- riscv_rsdp_escape will still treat ENABLE-ROBUST as DISABLE, so it's
-- invisible that riscv_rsdp_transactions actually implements that mode, but
-- some optimization opportunities will likely be missed during synthesis.
constant cTransactionCrcSupport: boolean := gCrcSupport or gPkgIdVariant = cPKGID_ASSIGN;

signal wEscapeToRsdp : tEscapeToRsdp;

begin
	yEscape: entity work.riscv_rsdp_escape
	generic map (
		gStartInJtag => gStartInJtag,
		gCrcSupport  => gCrcSupport,
		gPkgIdVariant=> gPkgIdVariant,
		gDTM_ID      => gDTM_ID
	)
	port map (
		iRst      => iRst,

		iClk      => iRSDP_Clk,
		iData     => iFrIoreg_Data,

		oPkgIDMatch => oPkgIDMatch,
		iPkgIDMatch => iPkgIDMatch,

		oPkgIdTgl  => oPkgIdTgl,
		iPkgIdTgl  => iPkgIdTgl,
		iPkgIdData => iPkgIdData,

		oUuidRst  => oUuidRst,
		oUuidEna  => oUuidEna,
		iUuidD    => iUuidD,

		oToRsdp   => wEscapeToRsdp
	);

	-- If you want to multiplex to JTAG back-end
	oUseJtag    <= wEscapeToRsdp.UseJtag;

	yTransactions: entity work.riscv_rsdp_transactions
	generic map (
		gAddressWidth => gAddressWidth,
		gCrcSupport   => cTransactionCrcSupport,
		gDTM_ID_MAX   => gDTM_ID_MAX
	)
	port map (
		iRst          => iRst,

		iRSDP_Clk     => iRSDP_Clk,
		iFrIoreg_Data => iFrIoreg_Data,
		oToIoreg_Drv  => oToIoreg_Drv,
		oToIoreg_Data => oToIoreg_Data,

		iFrEscape     => wEscapeToRsdp,

		oJtag_Instr   => oJtag_Instr,

		oJtag_CapDR   => oJtag_CapDR,
		iJtag_Op      => iJtag_Op,
		iJtag_Data    => iJtag_Data,

		oJtag_UpdDR   => oJtag_UpdDR,
		oJtag_Op      => oJtag_Op,
		oJtag_Addr    => oJtag_Addr,
		oJtag_Data    => oJtag_Data,

		oIntbusMOSI   => oIntbusMOSI,
		iIntbusData   => iIntbusData
	);
end architecture;
