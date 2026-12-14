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

entity riscv_rsdp_escape is
	generic (
		gStartInJtag : BOOLEAN;
		gCrcSupport  : BOOLEAN;
		gPkgIdVariant: tPkgIdVariant;
		gDTM_ID      : STD_LOGIC_VECTOR(15 downto 0)
	);
	port (
		iRst      : in STD_LOGIC;

		iClk      : in STD_LOGIC;
		iData     : in STD_LOGIC; -- that's from an input FLIP-FLOP!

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

		oToRsdp   : out tEscapeToRsdp
	);
end entity;

architecture rtl of riscv_rsdp_escape is

function fInitUseJtag return STD_LOGIC is
begin
	if gStartInJtag then
		return '1';
	else
		return '0';
	end if;
end function;

constant cToRsdpInit : tEscapeToRsdp := (
	RsdpEnable   => '0',
	RsdpWithCrc  => '0',
	UseJtag      => fInitUseJtag,
	WantResponse => '0',
	ResponseType => (others => '0'),
	pkgID        => (others => '0')
);

type tInput is record
	D : STD_LOGIC;
	pkgIdTgl : STD_LOGIC;
	pkgIdData : tPackageID;
	uuidD : STD_LOGIC;
	pkgIDMatch : STD_LOGIC;
end record;
signal wI : tInput;

type tReg is record
	Bits         : STD_LOGIC_VECTOR(1 downto 0);
	OnesDetected : STD_LOGIC;
	recvEncoded  : STD_LOGIC;
	BitCnt       : UNSIGNED(6 downto 0);

	endDo        : STD_LOGIC;
	doRandom     : STD_LOGIC;
	doST         : STD_LOGIC;
	doCrc        : STD_LOGIC;
	doSelect     : STD_LOGIC;
	doQuery      : STD_LOGIC;
	doQuery1     : STD_LOGIC;
	doAssign     : STD_LOGIC;
	doJtagResume : STD_LOGIC;
	checkCrc     : STD_LOGIC;
	checkSelect  : STD_LOGIC;
	checkUuid    : STD_LOGIC;
	checkPkgID   : STD_LOGIC;
	inParam      : STD_LOGIC;
	inSelect     : STD_LOGIC;

	ST           : STD_LOGIC_VECTOR(7 downto 0);
	Crc          : STD_LOGIC_VECTOR(5 downto 0);
	CrcError     : STD_LOGIC;
	SelDtmIDErr  : STD_LOGIC_VECTOR(3 downto 0);
	SelDtmIDok   : STD_LOGIC;
	SelPkgIDErr  : STD_LOGIC_VECTOR(3 downto 0);
	SelPkgIDok   : STD_LOGIC;
	SelPkgIDSet  : STD_LOGIC;

	withParam    : STD_LOGIC;
	withSelect   : STD_LOGIC;
	withQuery    : STD_LOGIC;
	isEnumerate  : STD_LOGIC;
	isAssign     : STD_LOGIC;
	isSelected   : STD_LOGIC;
	pre          : tEscapeToRsdp;
	toRsdp       : tEscapeToRsdp;

	pkgIDMatch   : STD_LOGIC;
	pkgIdTglSync : STD_LOGIC_VECTOR(2 downto 0);

	uuidRst      : STD_LOGIC;
	uuidStart    : STD_LOGIC;
	uuidCmpEna   : STD_LOGIC;
	uuidError    : STD_LOGIC;
	uuidEna      : STD_LOGIC;
	uuidBit      : STD_LOGIC;
	uuidIsOk     : STD_LOGIC;
end record;
constant cRegRst : tReg := (
	Bits         => (others => '0'),
	OnesDetected => '0',
	recvEncoded  => '0',
	BitCnt       => (others => '0'),

	endDo        => '0',
	doRandom     => '0',
	doST         => '0',
	doCrc        => '0',
	doSelect     => '0',
	doQuery      => '0',
	doQuery1     => '0',
	doAssign     => '0',
	doJtagResume => '0',
	checkCrc     => '0',
	checkSelect  => '0',
	checkUuid    => '0',
	checkPkgID   => '0',
	inParam      => '0',
	inSelect     => '0',

	ST           => (others => '0'),
	Crc          => (others => '0'),
	CrcError     => '0',
	SelDtmIDErr  => (others => '0'),
	SelDtmIDok   => '0',
	SelPkgIDErr  => (others => '0'),
	SelPkgIDok   => '0',
	SelPkgIDSet  => '0',

	withParam    => '0',
	withSelect   => '0',
	withQuery    => '0',
	isEnumerate  => '0',
	isAssign     => '0',
	isSelected   => '0',
	pre          => cEscapeToRsdpRst,
	toRsdp       => cToRsdpInit,

	pkgIDMatch   => '0',
	pkgIdTglSync => (others => '0'),

	uuidRst      => '0',
	uuidStart    => '0',
	uuidCmpEna   => '0',
	uuidError    => '0',
	uuidEna      => '0',
	uuidBit      => '0',
	uuidIsOk     => '0'
);
signal rS : tReg := cRegRst;
signal wS : tReg;

begin
	wI.D <= iData;
	wI.pkgIdTgl <= iPkgIdTgl;
	wI.pkgIdData <= iPkgIdData;
	wI.uuidD <= iUuidD;
	wI.pkgIDMatch <= iPkgIDMatch;

	oPkgIDMatch <= rS.pkgIDMatch;
	oPkgIdTgl <= rS.pkgIdTglSync(0);
	oUuidRst <= rS.uuidRst;
	oUuidEna <= rS.uuidEna;
	oToRsdp <= rS.toRsdp;
	pDFF: process(iRst, iClk)
	begin
		if iRst= '1' then
			rS <= cRegRst;
		elsif rising_edge(iClk) then
			rS <= wS;
		end if;
	end process;

	pComb: process(rS, wI)
		variable n : tReg;
		variable vCrcXor : STD_LOGIC;
	begin
		n := rS;
		n.bits(1) := wI.D;
		n.bits(0) := rS.bits(1);

		vCrcXor := (rS.Crc(0) xor (rS.Bits(1) and (not rS.doRandom))) and (not rS.doCrc);
		if rS.recvEncoded = '0' then
			n.endDo := '0';
			n.doRandom := '0';
			n.doST := '0';
			n.doSelect := '0';
			n.doCrc := '0';
			n.Crc := "111000";
			n.CrcError := '0';
			n.SelDtmIDErr := (others => '0');
			n.inParam := '0';
			n.inSelect := '0';
			n.SelPkgIDSet := '0';
			if gPkgIdVariant /= cPKGID_REPLICA then
				n.SelPkgIDErr := (others => '0');
				n.pkgIDMatch := '0';
			end if;
			if gPkgIdVariant = cPKGID_ASSIGN then
				n.doQuery := '0';
				n.doQuery1 := '0';
				n.doAssign := '0';
				n.uuidStart := '0';
				n.uuidCmpEna := '0';
				n.uuidError := '0';
				n.uuidIsOk := '0';
			end if;

			if wI.D='1' and rS.BitCnt=79 then
				-- wI.D contains 80th 1 bit in a row
				n.OnesDetected := '1';
			end if;

			-- rS.OnesDetected == 1 => Wait for JTAG_START
			if rS.OnesDetected = '1' and rS.Bits(0)='0' then
				n.OnesDetected := '0';
				if wI.D='0' and rS.Bits(1)='1' then
					-- Correct JTAG_START, => receive RANDOM.
					n.recvEncoded := '1';
					n.doRandom := '1';
				end if;
			end if;
			-- rS.doJtagResume='1' => Wait for JTAG_RESUME
			-- BitCnt keeps counting up after rS.doCrc
			if rS.doJtagResume='1' then
				n.Crc    := "111111";
				if
					-- Next bit is end of JTAG_RESUME
					rS.BitCnt(3 downto 0) = 9 or
					-- Next bit is start of QUERY. Keep BitCnt at 0 for first received query bit
					(rS.BitCnt(3 downto 0) = 10 and rS.isEnumerate='1')
				then
					n.endDo := '1';
				end if;
			end if;
		elsif wI.D = '0' then
			-- We are shifting encoded bits. wI.D = '0' => Receive one encoded bit.
			-- Bit value is in rS.Bits(1).

			-- CRC-6 ITU G.704, polynomial 0x30:
			n.Crc(3 downto 0) := rS.Crc(4 downto 1);
			n.Crc(4) := rS.Crc(5) xor vCrcXor;
			n.Crc(5) := vCrcXor;

			n.endDo := '0';
			if
				(rS.doRandom='1' and rS.BitCnt(4 downto 0) = 30) or
				(rS.doST='1'     and rS.BitCnt(2 downto 0) = 6) or
				(rS.doSelect='1' and rS.BitCnt(4 downto 0) = 30) or
				(rS.doQuery1='1' and rS.BitCnt(4 downto 0) = 30) or
				(rS.doAssign='1' and rS.BitCnt(3 downto 0) = 14)
			then
				n.endDo := '1';
			end if;

			if rS.endDo = '1' then
				n.doRandom := '0';
				n.doST := '0';
				n.doSelect := '0';
				n.doQuery1 := '0';
				n.doAssign := '0';
			end if;
			if rS.endDo = '1' and rS.doQuery1 = '1' then
				-- First cycle of QUERY has endDo asserted, so wait for doQuery1 = '1'
				n.doQuery := '0';
			end if;


			if rS.doRandom = '1' then
				if rS.Crc(0) /= rS.Bits(1) then
					n.recvEncoded := '0';
				elsif rS.endDo = '1' then
					n.doST := '1';
				end if;
			end if;

			if rS.doST = '1' then
				-- Shifting 8 Bit ST
				n.ST(7) := rS.Bits(1);
				n.ST(6 downto 0) := rS.ST(7 downto 1);
				if rS.endDo = '1' then
					n.doCrc := '1';
				end if;
			end if;

			for i in 0 to 3 loop
				if
					rS.doSelect = '1' and
					rS.BitCnt(4) = '0' and
					rS.BitCnt(3 downto 2) = i and
					rS.Bits(1) /= gDTM_ID(i*4 + TO_INTEGER(rS.BitCnt(1 downto 0)))
				then
					n.SelDtmIDErr(i) := '1';
				end if;
			end loop;
			if rS.doSelect = '1' and rS.endDo = '1' then
				n.doCrc := '1';
			end if;

			if rS.doSelect = '1' and rS.BitCnt(4) = '1' and rS.Bits(1) = '1' then
				n.SelPkgIDSet := '1';
			end if;
			if gPkgIdVariant /= cPKGID_REPLICA then
				for i in 0 to 3 loop
					if
						rS.doSelect = '1' and
						rS.BitCnt(4) = '1' and
						rS.BitCnt(3 downto 2) = i and
						rS.Bits(1) /= rS.toRsdp.pkgID(i*4 + TO_INTEGER(rS.BitCnt(1 downto 0)))
					then
						n.SelPkgIDErr(i) := '1';
					end if;
				end loop;
			end if;
			if gPkgIdVariant = cPKGID_ASSIGN then
				if rS.doAssign = '1' then
					n.pre.pkgID(15) := rS.Bits(1);
					n.pre.pkgID(14 downto 0) := rS.pre.pkgID(15 downto 1);
					if rS.endDo = '1' then
						n.doQuery := '1';
					end if;
				end if;
				if rS.doQuery = '1' and rS.BitCnt(6 downto 5)="11" then
					n.doQuery1 := '1';
				end if;
				if rS.doQuery1 = '1' and rS.endDo = '1' then
					n.doCrc := '1';
				end if;
			end if;

			if rS.doCrc = '1' and rS.Bits(1) /= (not rS.Crc(0)) then
				n.CrcError := '1';
			end if;
		end if;

		if rS.recvEncoded = '0' or wI.D = '0' then
			-- Received a bit (encoded or not encoded)
			n.BitCnt := rS.BitCnt + 1;
			if
				-- Currently counting '1' bits and received a '0' => reset
				-- Note: Also works when going from JTAG_START -> encode(RANDOM)
				-- because JTAG_START ends with wI.D == '0'
				(rS.recvEncoded = '0' and rS.doJtagResume='0' and wI.D='0') or
				-- End of some state
				rS.endDo = '1'
			then
				n.BitCnt := (others => '0');
			end if;
		end if;

		-- Predecode ST(7..0)
		-- Default: Treat everything as DISABLE
		n.pre.RsdpEnable := '0';
		n.pre.RsdpWithCrc := '0';
		n.pre.UseJtag := '0';
		n.pre.WantResponse := '0';
		n.pre.ResponseType := "00";
		n.withParam := '0';
		n.withSelect := '0';
		n.withQuery := '0';
		n.isEnumerate := '0';
		n.isAssign := '0';
		case rS.ST is
			when cRSDP_ESC_ST_ROBUST =>
				if gCrcSupport then
					n.pre.RsdpEnable := '1';
					n.pre.RsdpWithCrc := '1';
					n.pre.WantResponse := '1';
					n.pre.ResponseType := "00";
					n.withParam := not rS.inParam;
					n.withSelect := '1';
				end if;
				-- ROBUST not supported, treat like DISABLE
			when cRSDP_ESC_ST_FAST   =>
				n.pre.RsdpEnable := '1';
				n.pre.WantResponse := '1';
				n.pre.ResponseType := "01";
				n.withParam := not rS.inParam;
				n.withSelect := '1';
			when cRSDP_ESC_ST_RTNS   =>
				if gCrcSupport then
					if rS.toRsdp.RsdpEnable = '1' and rS.toRsdp.RsdpWithCrc='1' then
						-- ROBUST mode, send answer
						n.pre.RsdpEnable := '1';
						n.pre.RsdpWithCrc := '1';
						n.pre.WantResponse := '1';
						n.pre.ResponseType := "10";
					end if;
				end if;
				-- ROBUST not supported or in FAST mode, treat like DISABLE
			when cRSDP_ESC_ST_ENUM =>
				if gPkgIdVariant = cPKGID_ASSIGN then
					n.pre.WantResponse := '1';
					n.pre.ResponseType := "11";
					n.withParam := not rS.inParam;
					n.withQuery := '1';
					n.isEnumerate := '1';
				end if;
			when cRSDP_ESC_ST_ASSIGN =>
				if gPkgIdVariant = cPKGID_ASSIGN then
					n.pre.WantResponse := '1';
					n.pre.ResponseType := "11";
					n.withParam := not rS.inParam;
					n.withQuery := '1';
					n.isAssign := '1';
				end if;
			when cRSDP_ESC_ST_JTAG =>
				n.pre.UseJtag := '1';
			when others =>
				null;
		end case;

		if rS.recvEncoded = '1' and wI.D='1' and rS.Bits(1) = '1' then
			-- premature JTAG_END received
			n.recvEncoded := '0';
			n.doCrc := '0';
		end if;

		n.checkSelect := '0';
		if rS.inSelect='1' and rS.doCrc = '1' and wI.D='0' and rS.BitCnt(2 downto 0) = 1 then
			n.checkSelect := '1';
		end if;
		n.SelDtmIDok := '0';
		if rS.SelDtmIDErr = "0000" then
			n.SelDtmIDok := '1';
		end if;
		n.SelPkgIDok := '0';
		if rS.SelPkgIDErr = "0000" then
			n.SelPkgIDok := '1';
		end if;
		if rS.checkSelect = '1' then
			n.isSelected := '1';
			if rS.SelDtmIDok = '0' then
				n.isSelected := '0';
			end if;
			if gPkgIdVariant /= cPKGID_REPLICA then
				if rS.SelPkgIDSet = '1' and rS.SelPkgIDok = '0' then
					n.isSelected := '0';
				end if;
				if rS.SelPkgIDSet = '0'  or rS.SelPkgIDok = '1' then
					n.pkgIDMatch := '1';
				end if;
			end if;
		end if;
		if
			-- End of JTAG_RESUME => set to 0
			(rS.doJtagResume = '1' and rS.endDo = '1') or
			-- premature JTAG_END received in SELECT parameter
			(rS.inSelect='1' and rS.recvEncoded = '1' and wI.D='1' and rS.Bits(1) = '1') or
			-- CRC error in SELECT parameter
			(rS.inSelect='1' and rS.checkCrc = '1' and rS.CrcError='1')
		then
			n.isSelected  := '0';
		end if;
		n.checkPkgID := '0';
		if gPkgIdVariant = cPKGID_REPLICA then
			-- give iPkgIDMatch time to propagate
			if rS.inSelect='1' and rS.doCrc = '1' and wI.D='0' and rS.BitCnt(2 downto 0) = 3 then
				n.checkPkgID := '1';
			end if;
			if rS.checkPkgID = '1' and rS.SelPkgIDSet = '1' and wI.pkgIDMatch = '0' then
				n.isSelected := '0';
			end if;
		end if;


		n.uuidRst := '0';
		n.checkUuid := '0';
		n.uuidEna := '0';
		if gPkgIdVariant = cPKGID_ASSIGN then
			if rS.checkCrc = '1' and rS.CrcError='0' and rS.doJtagResume = '1' and rS.withQuery = '1' then
				n.uuidRst := '1';
			end if;
			if rS.doJtagResume = '1' and rS.withQuery = '1' and rS.BitCnt(3 downto 0) = 8 then
				-- Produce a single ENA strobe after reset, so that UUID provider
				-- can easily use an output register
				n.uuidEna := '1';
			end if;
			if rS.doQuery = '1' and wI.D = '0' and (rS.uuidStart = '1' or rS.isAssign = '1') then
				n.uuidEna := '1';
			end if;
			if rS.doQuery = '1' and wI.D = '0' then
				-- skip very first bit for QUERY comparisons
				n.uuidStart := '1';
				n.uuidBit := rS.Bits(1);   -- bit to compare to UUID
				if (rS.uuidBit = '1' and rS.uuidStart = '1') or rS.isAssign = '1' then
					-- Start comparison after 1st '1' bit if it's a QUERY
					n.uuidCmpEna := '1';
				end if;
			end if;
			if rS.uuidEna='1' and rS.uuidCmpEna='1' and wI.uuidD /= rS.uuidBit then
				n.uuidError := '1';
			end if;
			if rS.doQuery = '0' and rS.uuidStart = '1' and rS.uuidEna='1' then
				-- comparing last bit of UUID, next check for error in comparison
				n.checkUuid := '1';
			end if;
			if rS.checkUuid = '1' then
				n.uuidIsOk := not rS.uuidError;
			end if;
		end if;

		n.checkCrc := '0';
		if rS.doCrc = '1' and wI.D='0' and rS.BitCnt(2 downto 0) = 5 then
			-- receiving last bit of CRC, next bit is JTAG_END[0]
			-- next cycle: check CRC
			n.recvEncoded := '0';
			n.doCrc := '0';
			n.checkCrc := '1';
			n.doJtagResume := rS.withParam;
		end if;

		n.toRsdp.WantResponse := '0';
		n.toRsdp.ResponseType := "00";
		if rS.checkCrc = '1' and rS.CrcError='0' and rS.doJtagResume = '0' then
			-- receiving JTAG_END[0]
			n.toRsdp.WantResponse := rS.pre.WantResponse and (rS.isSelected or rS.uuidIsOk);
			n.toRsdp.ResponseType := rS.pre.ResponseType;
			n.toRsdp.RsdpEnable := rS.pre.RsdpEnable;
			n.toRsdp.RsdpWithCrc := rS.pre.RsdpWithCrc;
			n.toRsdp.UseJtag := rS.pre.UseJtag;
		end if;
		if rS.isSelected = '0' then
			-- if we are not selected, behave like DISABLED/JTAG
			n.toRsdp.RsdpEnable := '0';
			n.toRsdp.RsdpWithCrc := '0';
		end if;
		if gPkgIdVariant /= cPKGID_REPLICA then
			-- Sync iPkgIdTgl to RSDP iClk
			n.pkgIdTglSync(2) := wI.pkgIdTgl;
			n.pkgIdTglSync(1) := rS.pkgIdTglSync(2);
			n.pkgIdTglSync(0) := rS.pkgIdTglSync(1);
			if rS.pkgIdTglSync(1)/=rS.pkgIdTglSync(0) then
				n.toRsdp.pkgID := wI.pkgIdData;
			end if;
		end if;
		if gPkgIdVariant = cPKGID_ASSIGN then
			if rS.isAssign = '1' and rS.checkCrc = '1' and rS.uuidIsOk='1' and rS.CrcError='0' then
				n.toRsdp.pkgID := rS.pre.pkgID;
			end if;
		end if;

		if rS.checkCrc = '1' and rS.CrcError='1' then
			n.doJtagResume := '0';
		end if;
		if rS.doJtagResume = '1' and rS.endDo = '1' then
			n.doJtagResume := '0';
			if wI.D='0' and rS.Bits(1)='1' then
				-- received correct JTAG_RESUME[1..0]
				n.recvEncoded := '1';
				n.inParam := '1';
				n.inSelect := rS.withSelect;
				n.doSelect := rS.withSelect;
				if gPkgIdVariant = cPKGID_ASSIGN then
					n.doQuery := rS.isEnumerate;
					n.doAssign := rS.isAssign;
				end if;
			end if;
		end if;

		if not gCrcSupport then
			n.pre.RsdpWithCrc := '0';
			n.toRsdp.RsdpWithCrc := '0';
		end if;

		if gPkgIdVariant /= cPKGID_ASSIGN then
			n.doQuery := '0';
			n.doQuery1 := '0';
			n.doAssign := '0';
			n.isEnumerate := '0';
			n.isAssign := '0';
			n.uuidStart := '0';
			n.uuidCmpEna := '0';
			n.uuidError := '0';
			n.uuidBit := '0';
			n.uuidIsOk := '0';
		end if;
		if gPkgIdVariant = cPKGID_REPLICA then
			n.SelPkgIDErr := (others => '0');
			n.SelPkgIDok := '0';
			n.pkgIDMatch := '0';
			n.pre.pkgID := (others => '0');
			n.pkgIdTglSync := (others => '0');
			n.toRsdp.pkgID := (others => '0');
		end if;
		wS <= n;
	end process;
end architecture;
