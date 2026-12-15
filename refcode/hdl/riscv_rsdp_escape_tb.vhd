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
use IEEE.numeric_std.all;
use work.riscv_rsdp_pkg.all;

entity riscv_rsdp_escape_tb is
end entity;

architecture sim of riscv_rsdp_escape_tb is

constant cReportOK : boolean := false;
constant cClkCycle : time := 20 ns;
constant cOneBits: STD_LOGIC_VECTOR(127 downto 0) := (others => '1');

signal wEndSim : boolean := false;
signal iRst  : STD_LOGIC;

signal iClk  : STD_LOGIC;
signal iData : STD_LOGIC;
signal riData: STD_LOGIC;
signal oDut  : tEscapeToRsdp;
signal oDut2 : tEscapeToRsdp;
signal wPkgIDMatch : STD_LOGIC;
signal wPkgIDMatchGate : STD_LOGIC := '1';
signal wPkgIDMatch2 : STD_LOGIC;

signal wClkSys    : STD_LOGIC;
signal wPkgIDWr   : STD_LOGIC;
signal wPkgIDData : tPackageID;

signal oPkgIDTgl  : STD_LOGIC;
signal rPkgIDTgl  : STD_LOGIC_VECTOR(2 downto 0);
signal rPkgIDData : tPackageID;
signal rPkgIDState: STD_LOGIC_VECTOR(1 downto 0);
signal rPkgIDTglWr: STD_LOGIC;

subtype tUuid is STD_LOGIC_VECTOR(127 downto 0);
constant cDTM_ID : STD_LOGIC_VECTOR(15 downto 0) := X"4455";
constant cDTM_ID2: STD_LOGIC_VECTOR(15 downto 0) := X"44AA";
constant cUuid : tUuid := x"98bf24b6_2e5d_4276_99f3_699096cb52bb"; -- 98bf24b6-2e5d-4276-99f3-699096cb52bb
constant cPackageID : tPackageID := X"1234";
constant cPackageID2: tPackageID := X"6789";

signal oUuidRst : STD_LOGIC;
signal oUuidEna : STD_LOGIC;
signal iUuidD   : STD_LOGIC;

constant cErrRespStrMiss  : NATURAL := 1;
constant cErrRespStrExtra : NATURAL := 2;
constant cErrRsdpEna      : NATURAL := 3;
constant cErrCrcEna       : NATURAL := 4;
constant cErrUseJtag      : NATURAL := 5;
constant cErrRespStrType  : NATURAL := 6;
constant cErrPkgId        : NATURAL := 7;

constant cErrLastNr       : NATURAL := cErrPkgId;

type tErrCntArray is array(1 to cErrLastNr) of NATURAL;
type tErrNameArray is array(1 to cErrLastNr) of STRING(1 to 20);
constant cErrorNames : tErrNameArray := (
	"WantResponse missing",
	"WantResponse extra  ",
	"RsdpEnable wrong    ",
	"RsdpWithCrc wrong   ",
	"UseJtag wrong       ",
	"ResponseType wrong  ",
	"PackageId wrong     "
);

type tSimState is record
	uuid : tUuid;
	escSelect : STD_LOGIC_VECTOR(31 downto 0);
	uuidCmpBit   : NATURAL;

	bitErrorUuid     : NATURAL;
	bitErrorRandom   : NATURAL;
	bitErrorCrcSt    : NATURAL;
	bitErrorCrcParam : NATURAL;

	dtmID : STD_LOGIC_VECTOR(15 downto 0);
	pkgID : tPackageID;
	injectBitError : NATURAL;
	errCnt : tErrCntArray;
end record;
constant cSimStateRst : tSimState := (
	uuid => cUuid,
	escSelect => (others => '0'),
	uuidCmpBit => 0,

	bitErrorUuid     => 0,
	bitErrorRandom   => 0,
	bitErrorCrcSt    => 0,
	bitErrorCrcParam => 0,

	dtmID => (others => '0'),
	pkgID => (others => '0'),
	injectBitError => 0,
	errCnt => (others => 0)
);

type tReportString is record
	l : NATURAL;
	s : STRING(1 to 1024);
end record;
constant cReportStringRst : tReportString := (
	l => 0,
	s => (others => ' ')
);
procedure pStrAppend(
	dst : inout tReportString;
	constant src : in STRING
) is
	variable vNewL : NATURAL;
begin
	vNewL := dst.l + src'length;
	if vNewL > 1024 then
		vNewL := 1024;
	end if;
	dst.s(dst.l+1 to vNewL) := src(1 to (vNewL - dst.l));
	dst.l := vNewL;
end procedure;
procedure pStrAppend(
	dst : inout tReportString;
	constant src : in CHARACTER
) is
	variable vNewL : NATURAL;
begin
	if vNewL >= 1024 then
		return;
	end if;
	vNewL := dst.l + 1;
	dst.s(dst.l+1) := src;
	dst.l := vNewL;
end procedure;

function fToHexStr(
	ivVector : in STD_LOGIC_VECTOR
) return string is
	constant cNibbles : integer := (ivVector'LENGTH+3)/4;
	variable vRes : STRING(1 to cNibbles + 2);
	variable vVec : STD_LOGIC_VECTOR(cNibbles*4-1 downto 0);
	variable vNibble : STD_LOGIC_VECTOR(3 downto 0);
begin
	vVec:=(others => '0');
	vVec(ivVector'LENGTH-1 downto 0):=ivVector;
	vRes(1 to 2):="0x";
	for i in 1 to cNibbles loop
		vNibble:=vVec((cNibbles-i)*4+3 downto (cNibbles-i)*4+0);
		case vNibble is
			when "0000" => vRes(i+2) := '0';
			when "0001" => vRes(i+2) := '1';
			when "0010" => vRes(i+2) := '2';
			when "0011" => vRes(i+2) := '3';
			when "0100" => vRes(i+2) := '4';
			when "0101" => vRes(i+2) := '5';
			when "0110" => vRes(i+2) := '6';
			when "0111" => vRes(i+2) := '7';
			when "1000" => vRes(i+2) := '8';
			when "1001" => vRes(i+2) := '9';
			when "1010" => vRes(i+2) := 'A';
			when "1011" => vRes(i+2) := 'B';
			when "1100" => vRes(i+2) := 'C';
			when "1101" => vRes(i+2) := 'D';
			when "1110" => vRes(i+2) := 'E';
			when "1111" => vRes(i+2) := 'F';
			when others => vRes(i+2) := 'X';
		end case;
	end loop;
	return vRes;
end function;
function fToHexStr(
	iBit : in STD_LOGIC
) return string is
	variable vRes : STRING(1 to 3);
begin
	vRes(1 to 2):="0x";
	if iBit = '0' then
		vRes(3) := '0';
	elsif iBit = '1' then
		vRes(3) := '1';
	else
		vRes(3) := '-';
	end if;
	return vRes;
end function;

procedure pSendBits(
	iData           : in STD_LOGIC_VECTOR;
	signal oClk     : out STD_LOGIC;
	signal oData    : out STD_LOGIC
) is
	constant cData : STD_LOGIC_VECTOR(iData'length-1 downto 0) := iData;
begin
	for i in cData'low to cData'high loop
		oClk  <= '0';
		oData <= cData(i);
		wait for cClkCycle/2;
		oClk  <= '1';
		wait for cClkCycle/2;
	end loop;
	oClk <= '0';
end procedure;

procedure pSendBits(
	iData           : in STD_LOGIC_VECTOR;
	iBitError       : in NATURAL;
	signal oClk     : out STD_LOGIC;
	signal oData    : out STD_LOGIC
) is
	constant cData : STD_LOGIC_VECTOR(iData'length-1 downto 0) := iData;
begin
	for i in cData'low to cData'high loop
		oClk  <= '0';
		if i = iBitError then
			oData <= not cData(i);
		else
			oData <= cData(i);
		end if;
		wait for cClkCycle/2;
		oClk  <= '1';
		wait for cClkCycle/2;
	end loop;
	oClk <= '0';
end procedure;

subtype tLfsr is STD_LOGIC_VECTOR(5 downto 0);
function fNextLfsr(
	iLfsr : in tLfsr;
	iBit  : in STD_LOGIC
) return tLfsr is
	variable ret: tLfsr;
begin
	ret(0) := iLfsr(1);
	ret(1) := iLfsr(2);
	ret(2) := iLfsr(3);
	ret(3) := iLfsr(4);
	ret(4) := iLfsr(5) xor iLfsr(0) xor iBit;
	ret(5) :=              iLfsr(0) xor iBit;
	return ret;
end function;

subtype tSelectData is STD_LOGIC_VECTOR(39 downto 0);
type tTmsSequence is record
	length: NATURAL;
	bits: STD_LOGIC_VECTOR(511 downto 0);
	jtagEnd1st: NATURAL;
	jtagEnd2nd: NATURAL;
end record;
constant cTmsSequenceRst : tTmsSequence := (
	length => 0,
	bits => (others => '0'),
	jtagEnd1st => 1024,
	jtagEnd2nd => 1024
);

function fGetEncoded(
	iData: in STD_LOGIC_VECTOR;
	iCrcError: in NATURAL
) return tTmsSequence is
	variable ret    : tTmsSequence;
	variable lfsr   : tLfsr;
	variable l      : natural;
	constant cData : STD_LOGIC_VECTOR(iData'length-1 downto 0) := iData;
begin
	ret := cTmsSequenceRst;
	l := 0;
	lfsr := (others => '1');
	for idx in 0 to cData'high loop
		if cData(idx) = '0' then
			ret.bits(l) := '0';
			l:=l+1;
		else
			ret.bits(l+1 downto l) := "01";
			l:=l+2;
		end if;
		lfsr := fNextLfsr(lfsr, cData(idx));
	end loop;
	if iCrcError>=1 and iCrcError<=6 then
		lfsr(iCrcError - 1) := not lfsr(iCrcError - 1);
	end if;
	lfsr := not lfsr;
	for idx in 0 to 5 loop
		if lfsr(0) = '0' then
			ret.bits(l) := '0';
			l:=l+1;
		else
			ret.bits(l+1 downto l) := "01";
			l:=l+2;
		end if;
		lfsr := "0"&lfsr(5 downto 1);
	end loop;
	ret.length := l;
	return ret;
end function;

function fGenTmsSequence(
	iData: in tRsdpEscST;
	iSim : in tSimState
) return tTmsSequence is
	variable vUuid   : tUuid := fUuidToTransmissionOrder(iSim.uuid);
	variable vBit    : STD_LOGIC;
	constant cSelect : STD_LOGIC_VECTOR(31 downto 0) := iSim.escSelect;
	variable vQuery  : STD_LOGIC_VECTOR(143 downto 0);
	variable ret     : tTmsSequence;
	variable enc     : tTmsSequence;
	variable l       : natural;
	variable lfsr    : tLfsr;
begin
	if iSim.bitErrorUuid >= 1 and iSim.bitErrorUuid <= 128 then
		vUuid(iSim.bitErrorUuid - 1) := not vUuid(iSim.bitErrorUuid - 1);
	end if;

	ret := cTmsSequenceRst;

	ret.bits(2 downto 0) := "010";
	l := 3;

	-- Generate RANDOM
	lfsr := "111000";
	for idx in 0 to 31 loop
		vBit := lfsr(0);
		if idx + 1 = iSim.bitErrorRandom then
			vBit := not vBit;
		end if;
		if vBit = '0' then
			ret.bits(l) := '0';
			l:=l+1;
		else
			ret.bits(l+1 downto l) := "01";
			l:=l+2;
		end if;
		lfsr := fNextLfsr(lfsr, '0');
	end loop;

	enc := fGetEncoded(iData, iSim.bitErrorCrcSt);
	ret.bits(l + enc.length-1 downto l) := enc.bits(enc.length-1 downto 0);
	l := l + enc.length;

	-- start JTAG_END without trailing "0"
	ret.jtagEnd1st := l;
	ret.bits(l+1 downto l) := "11";
	l:=l+2;
	if iData = cRSDP_ESC_ST_ROBUST or iData = cRSDP_ESC_ST_FAST then
		-- trailing "0" + JTAG_RESUME
		ret.bits(l+2 downto l) := "010";
		l:=l+3;
		-- send SELECT (encoded)
		enc := fGetEncoded(cSelect, iSim.bitErrorCrcParam);
		ret.bits(l + enc.length-1 downto l) := enc.bits(enc.length-1 downto 0);
		l := l + enc.length;
		-- start JTAG_END without trailing "0"
		ret.jtagEnd2nd := l;
		ret.bits(l+1 downto l) := "11";
		l:=l+2;
	elsif iData = cRSDP_ESC_ST_ENUM then
		-- trailing "0" + JTAG_RESUME
		ret.bits(l+2 downto l) := "010";
		l:=l+3;
		vQuery(0) := '0';
		vQuery(128 downto 1) := vUuid;
		vQuery(iSim.uuidCmpBit) := '1';
		if iSim.uuidCmpBit > 0 then
			vQuery(iSim.uuidCmpBit - 1 downto 0) := (others => '0');
		end if;
		enc := fGetEncoded(vQuery(128 downto 0), iSim.bitErrorCrcParam);
		ret.bits(l + enc.length - 1 downto l) := enc.bits(enc.length - 1 downto 0);
		l := l + enc.length;

		ret.bits(l+1 downto l) := "11"; -- JTAG_END
		l := l + 2;
	elsif iData = cRSDP_ESC_ST_ASSIGN then
		-- trailing "0" + JTAG_RESUME
		ret.bits(l+2 downto l) := "010";
		l:=l+3;
		vQuery(15 downto 0) := iSim.pkgID;
		vQuery(143 downto 16) := vUuid;
		enc := fGetEncoded(vQuery(143 downto 0), iSim.bitErrorCrcParam);
		ret.bits(l + enc.length - 1 downto l) := enc.bits(enc.length - 1 downto 0);
		l := l + enc.length;

		ret.bits(l+1 downto l) := "11"; -- JTAG_END
		l := l + 2;
	end if;

	ret.length := l;
	return ret;
end function;

function fGetSeqName(
	constant iCmd : in tRsdpEscST
) return STRING is
begin
	case iCmd is
		when cRSDP_ESC_ST_DISABLE =>
			return "Switching sequence: DISABLE      ";
		when cRSDP_ESC_ST_ROBUST =>
			return "Switching sequence: ENABLE-ROBUST";
		when cRSDP_ESC_ST_FAST =>
			return "Switching sequence: ENABLE-FAST  ";
		when cRSDP_ESC_ST_JTAG =>
			return "Switching sequence: ENABLE-JTAG  ";
		when cRSDP_ESC_ST_RTNS =>
			return "Switching sequence: RETRANSMIT   ";
		when cRSDP_ESC_ST_ENUM =>
			return "Switching sequence: ENUMERATE    ";
		when cRSDP_ESC_ST_ASSIGN =>
			return "Switching sequence: ASSIGN       ";
		when others =>
			return "Switching sequence: UNKNOWN      ";
	end case;
end function;

procedure pCheckSequence(
	constant iCmd : in tRsdpEscST;
	ioSim : inout tSimState;

	signal oClk   : out STD_LOGIC;
	signal oData  : out STD_LOGIC;

	signal iDut   : in tEscapeToRsdp
) is
	variable vBitError : NATURAL;
	variable tmsSeq : tTmsSequence;
	variable vRpt : tReportString := cReportStringRst;
	variable vCurPkgID     : tPackageID;
	variable vRsdpEnable   : STD_LOGIC := '0';
	variable vRsdpWithCrc  : STD_LOGIC := '0';
	variable vUseJtag      : STD_LOGIC := '0';
	variable vWantResponse : STD_LOGIC := '0';
	variable vResponseType : STD_LOGIC_VECTOR(1 downto 0) := "00";
	variable vCheckPkgID   : BOOLEAN := false;
	variable vHasError     : BOOLEAN;
	variable vIsWrong      : BOOLEAN;
begin
	case iCmd is
		when cRSDP_ESC_ST_DISABLE =>
			null;
		when cRSDP_ESC_ST_ROBUST =>
			vRsdpEnable     := '1';
			vRsdpWithCrc    := '1';
			vWantResponse   := '1';
			vResponseType   := "00";
		when cRSDP_ESC_ST_FAST =>
			vRsdpEnable     := '1';
			vRsdpWithCrc    := '0';
			vWantResponse   := '1';
			vResponseType   := "01";
		when cRSDP_ESC_ST_JTAG =>
			vUseJtag        := '1';
		when cRSDP_ESC_ST_RTNS =>
			vRsdpEnable     := '1';
			vRsdpWithCrc    := '1';
			vWantResponse   := '1';
			vResponseType   := "10";
		when cRSDP_ESC_ST_ENUM =>
			vWantResponse := '1';
			vResponseType := "11";
		when cRSDP_ESC_ST_ASSIGN =>
			vWantResponse := '1';
			vResponseType := "11";
			vCheckPkgID   := true;
		when others =>
			null;
	end case;
	vBitError := ioSim.injectBitError;
	ioSim.injectBitError := 0;

	pSendBits(X"000", oClk, oData);
	vCurPkgID := iDut.pkgID;
	vHasError := false;
	if vBitError > 10000 then
		-- Define number of extra '1' bits to send
		pSendBits(cOneBits(vBitError - 10001 downto 0), oClk, oData);
		vBitError := 0;
	end if;
	if vBitError = 0 or vBitError > 80 then
		pSendBits(cOneBits(79 downto 0), oClk, oData);
	else
		vHasError := true;
		pSendBits(cOneBits(79 downto 0), vBitError - 1, oClk, oData);
	end if;

	tmsSeq := fGenTmsSequence(iCmd, ioSim);

	pStrAppend(vRpt, LF & LF & "-----------------------------------------------------------------------------");
	pStrAppend(vRpt, LF & fGetSeqName(iCmd));
	if vBitError > 0 then
		pStrAppend(vRpt, LF & "injected LINE bit error at bit " & integer'image(vBitError - 1));
	end if;
	if vBitError > 80 then
		pStrAppend(vRpt, LF & "LINE bit error in TMS sequence at " & integer'image(vBitError - 81));
	end if;
	if ioSim.bitErrorUuid >= 1 and ioSim.bitErrorUuid <= 128 then
		if
			iCmd = cRSDP_ESC_ST_ASSIGN or
			(iCmd = cRSDP_ESC_ST_ENUM and ioSim.bitErrorUuid > ioSim.uuidCmpBit)
		then
			pStrAppend(vRpt, LF & "injected bit error in UUID at " & integer'image(ioSim.bitErrorUuid - 1));
		end if;
	end if;
	if ioSim.bitErrorRandom >= 1 and ioSim.bitErrorRandom <= 32 then
		pStrAppend(vRpt, LF & "injected bit error in RANDOM at " & integer'image(ioSim.bitErrorRandom - 1));
	end if;
	if ioSim.bitErrorCrcSt >= 1 and ioSim.bitErrorCrcSt <= 6 then
		pStrAppend(vRpt, LF & "injected bit error in CRC(ST) at " & integer'image(ioSim.bitErrorCrcSt - 1));
	end if;
	if (
		iCmd = cRSDP_ESC_ST_ROBUST or
		iCmd = cRSDP_ESC_ST_FAST or
		iCmd = cRSDP_ESC_ST_ENUM or
		iCmd = cRSDP_ESC_ST_ASSIGN
	) and ioSim.bitErrorCrcParam>=1 and ioSim.bitErrorCrcParam<=6
	then
		pStrAppend(vRpt, LF & "injected bit error in CRC(PARAMETER) at " & integer'image(ioSim.bitErrorCrcParam - 1));
	end if;
	pStrAppend(vRpt,
		LF & "tmsSeq.length: 0.." & integer'image(tmsSeq.length - 1) &
		LF & "tmsSeq.bits: "   & fToHexStr("0" & tmsSeq.bits(tmsSeq.length-1 downto 0))
	);
	if vBitError <= 80 or vBitError > tmsSeq.length + 80 then
		pSendBits(tmsSeq.bits(tmsSeq.length-1 downto 0), oClk, oData);
	else
		vHasError := true;
		pSendBits(tmsSeq.bits(tmsSeq.length-1 downto 0), vBitError - 81 , oClk, oData);
	end if;
	if vBitError >= tmsSeq.jtagEnd1st + 81 and vBitError < tmsSeq.jtagEnd1st + 84 then
		vHasError := false;
	end if;
	if vBitError >= tmsSeq.jtagEnd2nd + 81 and vBitError < tmsSeq.jtagEnd2nd + 84 then
		vHasError := false;
	end if;
	if ioSim.bitErrorUuid >= 1 and ioSim.bitErrorUuid <= 128 then
		if iCmd = cRSDP_ESC_ST_ASSIGN then
			vHasError := true;
		elsif iCmd = cRSDP_ESC_ST_ENUM and ioSim.bitErrorUuid > ioSim.uuidCmpBit then
			vHasError := true;
		end if;
	end if;
	if iCmd = cRSDP_ESC_ST_ROBUST or iCmd = cRSDP_ESC_ST_FAST then
		if ioSim.escSelect(15 downto 0) /= ioSim.dtmID then
			vHasError := true;
		end if;
		if
			ioSim.escSelect(31 downto 16) /= X"0000" and
			ioSim.escSelect(31 downto 16) /= ioSim.pkgID
		then
			vHasError := true;
		end if;
	end if;
	if ioSim.bitErrorRandom >= 1 and ioSim.bitErrorRandom <= 32 then
		vHasError := true;
	end if;
	if ioSim.bitErrorCrcSt >= 1 and ioSim.bitErrorCrcSt <= 6 then
		vHasError := true;
	end if;
	if (
		iCmd = cRSDP_ESC_ST_ROBUST or
		iCmd = cRSDP_ESC_ST_FAST or
		iCmd = cRSDP_ESC_ST_ENUM or
		iCmd = cRSDP_ESC_ST_ASSIGN
	) and ioSim.bitErrorCrcParam>=1 and ioSim.bitErrorCrcParam<=6
	then
		vHasError := true;
	end if;
	if vHasError then
		vWantResponse := '0';
		vResponseType := "00";
		vRsdpEnable   := '0';
		vRsdpWithCrc  := '0';
		vUseJtag      := '0';
	end if;

	ioSim.bitErrorUuid := 0;
	ioSim.bitErrorRandom := 0;
	ioSim.bitErrorCrcSt := 0;
	ioSim.bitErrorCrcParam := 0;
	vIsWrong := false;
	if vWantResponse='1' then
		if iDut.WantResponse='0' then
			vIsWrong := true;
			ioSim.errCnt(cErrRespStrMiss) := ioSim.errCnt(cErrRespStrMiss) + 1;
			pStrAppend(vRpt, LF & "ERROR: WantResponse de-asserted!");
		else
			if cReportOK then
				pStrAppend(vRpt, LF & "OK   : WantResponse asserted");
			end if;
			if vResponseType /= iDut.ResponseType then
				ioSim.errCnt(cErrRespStrType) := ioSim.errCnt(cErrRespStrType) + 1;
				pStrAppend(vRpt,
					LF & "ERROR: Wrong ResponseType" &
					LF & "is     : " & fToHexStr(iDut.ResponseType) &
					LF & "should : " & fToHexStr(vResponseType)
				);
			elsif cReportOK then
				pStrAppend(vRpt, LF & "OK   : ResponseType correct = " & fToHexStr(vResponseType));
			end if;
		end if;
	else
		if iDut.WantResponse='1' then
			vIsWrong := true;
			ioSim.errCnt(cErrRespStrExtra) := ioSim.errCnt(cErrRespStrExtra) + 1;
			pStrAppend(vRpt, LF & "ERROR: WantResponse asserted!");
		elsif cReportOK then
			pStrAppend(vRpt, LF & "OK   : WantResponse de-asserted");
		end if;
	end if;

	-- Send last bit of JTAG_END
	pSendBits("0", oClk, oData);

	if vRsdpEnable /= iDut.RsdpEnable then
		vIsWrong := true;
		ioSim.errCnt(cErrRsdpEna) := ioSim.errCnt(cErrRsdpEna) + 1;
		pStrAppend(vRpt,
			LF & "ERROR: Wrong RsdpEnable" &
			LF & "is     : " & fToHexStr(iDut.RsdpEnable) &
			LF & "should : " & fToHexStr(vRsdpEnable)
		);
	elsif cReportOK then
		pStrAppend(vRpt, LF & "OK   : RsdpEnable correct = " & fToHexStr(vRsdpEnable));
	end if;
	if vRsdpWithCrc /= iDut.RsdpWithCrc then
		vIsWrong := true;
		ioSim.errCnt(cErrCrcEna) := ioSim.errCnt(cErrCrcEna) + 1;
		pStrAppend(vRpt,
			LF & "ERROR: Wrong RsdpWithCrc" &
			LF & "is     : " & fToHexStr(iDut.RsdpWithCrc) &
			LF & "should : " & fToHexStr(vRsdpWithCrc)
		);
	elsif cReportOK then
		pStrAppend(vRpt, LF & "OK   : RsdpWithCrc correct = " & fToHexStr(vRsdpWithCrc));
	end if;
	if vUseJtag /= iDut.UseJtag then
		vIsWrong := true;
		ioSim.errCnt(cErrUseJtag) := ioSim.errCnt(cErrUseJtag) + 1;
		pStrAppend(vRpt,
			LF & "ERROR: Wrong UseJtag" &
			LF & "is     : " & fToHexStr(iDut.UseJtag) &
			LF & "should : " & fToHexStr(vUseJtag)
		);
	elsif cReportOK then
		pStrAppend(vRpt, LF & "OK   : UseJtag correct = " & fToHexStr(vUseJtag));
	end if;

	if vCheckPkgID then
		if not vHasError then
			vCurPkgID := ioSim.pkgID;
		end if;
		if vCurPkgID /= iDut.pkgID then
			vIsWrong := true;
			ioSim.errCnt(cErrPkgId) := ioSim.errCnt(cErrPkgId) + 1;
			pStrAppend(vRpt,
				LF & "ERROR: Wrong PackageID" &
				LF & "is     : " & fToHexStr(iDut.pkgID) &
				LF & "should : " & fToHexStr(vCurPkgID)
			);
		elsif cReportOK then
			pStrAppend(vRpt, LF & "OK   : PackageID correct = " & fToHexStr(vCurPkgID));
		end if;
	end if;

	pStrAppend(vRpt, LF);

	if vIsWrong or cReportOK then
		report vRpt.s(1 to vRpt.l);
	end if;
	pSendBits(X"000", oClk, oData);
end procedure;

procedure pReportErrors(
	iSimState : in tSimState
) is
	variable vRpt : tReportString := cReportStringRst;
	variable vHaveErrors : boolean;
begin
	vHaveErrors := false;
	for i in iSimState.errCnt'range loop
		if iSimState.errCnt(i) > 0 then
			vHaveErrors := true;
		end if;
	end loop;
	if not vHaveErrors then
		pStrAppend(vRpt, LF &
			LF & "------------------------------------" &
			LF & "---- All OK                       --" &
			LF & "------------------------------------" &
			LF
		);
		report vRpt.s(1 to vRpt.l);
		return;
	end if;
	pStrAppend(vRpt, LF & LF & "Error Summary:");
	for i in iSimState.errCnt'range loop
		if iSimState.errCnt(i) > 0 then
			pStrAppend(vRpt, LF & cErrorNames(i) & " : " & integer'image(iSimState.errCnt(i)));
		end if;
	end loop;
	pStrAppend(vRpt, LF);
	report vRpt.s(1 to vRpt.l) severity error;
end procedure;

begin
	process(iRst, iClk)
	begin
		if iRst = '1' then
			riData <= '0' after cClkCycle/4;
		elsif rising_edge(iClk) then
			riData <= iData after cClkCycle/4;
		end if;
	end process;

	yDut: entity work.riscv_rsdp_escape
	generic map (
		gStartInJtag  => false,
		gCrcSupport   => true,
		gPkgIDVariant => cPKGID_ASSIGN,
		gDTM_ID       => cDTM_ID
	)
	port map (

		iRst      => iRst,

		iClk      => iClk,
		iData     => riData,

		oPkgIDMatch => wPkgIDMatch,
		iPkgIDMatch => '0',

		oPkgIDTgl  => oPkgIDTgl,
		iPkgIDTgl  => rPkgIDTglWr,
		iPkgIDData => rPkgIDData,

		oUuidRst  => oUuidRst,
		oUuidEna  => oUuidEna,
		iUuidD    => iUuidD,

		oToRsdp   => oDut
	);

	-- allow stimulus code to use yDut2 to test "no multidrop supported"
	-- implementation
	wPkgIDMatch2 <= wPkgIDMatch and wPkgIDMatchGate;

	yDut2: entity work.riscv_rsdp_escape
	generic map (
		gStartInJtag => false,
		gCrcSupport  => true,
		gPkgIDVariant=> cPKGID_REPLICA,
		gDTM_ID      => cDTM_ID2
	)
	port map (

		iRst      => iRst,

		iClk      => iClk,
		iData     => riData,

		oPkgIDMatch => open,
		iPkgIDMatch => wPkgIDMatch2,

		oUuidRst  => open,
		oUuidEna  => open,
		iUuidD    => '0',

		oToRsdp   => oDut2
	);

	-- provide constant UUID to UUT
	yUuidProvider: entity work.riscv_rsdp_uuid_provider
	port map (
		iRst        => iRst,

		iUuid       => cUuid,

		iRsdpClk    => iClk,
		iUuidRst    => oUuidRst,
		iUuidEna    => oUuidEna,
		oUuidD      => iUuidD
	);

	pClkInt: process
	begin
		wClkSys <= '0';
		while not wEndSim loop
			wait for 3 ns;
			wClkSys <= '1';
			wait for 3 ns;
			wClkSys <= '0';
		end loop;
		wait;
	end process;

	-- Example how to implement external PackageID synchronization
	pPkgID: process(iRst, wClkSys)
	begin
		if iRst='1' then
			rPkgIDTgl <= (others => '0');
			rPkgIDState <= (others => '0');
			rPkgIDData <= (others => '0');
			rPkgIDTglWr <= '0';
		elsif rising_edge(wClkSys) then
			-- Sync oPkgIDTgl to system clock
			rPkgIDTgl <= oPkgIDTgl & rPkgIDTgl(2 downto 1);

			-- Why so complicated
			-- Szenario:
			-- You set a new package ID (wPkgIDWr == 1)
			-- No RCLK edges arrive
			-- You set ANOTHER new package ID (wPkgIDWr == 1);
			-- while you are doing that RCLK edges arrive.
			-- => You are now not sure if the new package ID
			--    was accepted or the previous one
			-- => Workaround: Transmit the new package ID a 2nd time.
			-- Here:
			--    rPkgIDState = "00"     nothing to transmit
			--    rPkgIDState = "10"     wait for package ID to be accepted.
			--    rPkgIDState = "11"     wait for package ID to be accepted,
			--                           and then transmit a 2nd time.
			if wPkgIDWr='1' then
				rPkgIDData <= wPkgIDData;
				rPkgIDState(1) <= '1'; -- new data
				rPkgIDState(0) <= rPkgIDState(1);
			elsif rPkgIDTgl(1) /= rPkgIDTgl(0) then
				-- data accepted
				rPkgIDState(0) <= '0';
				rPkgIDState(1) <= rPkgIDState(0);
			end if;
			rPkgIDTglWr <= rPkgIDTgl(0) xor rPkgIDState(1);
		end if;
	end process;

	pData : process
		variable vSimState : tSimState := cSimStateRst;
		variable vTms : tTmsSequence;
	begin
		wPkgIDWr <= '0';
		wPkgIDData <= (others => '0');
		wEndSim <= false;
		iRst  <= '1';
		iClk  <= '0';
		iData <= '0';
		wait for cClkCycle*3;
		iRst  <= '0';
		wait for cClkCycle;

		-- ENUMERATE with correct UUID
		pCheckSequence(cRSDP_ESC_ST_ENUM, vSimState, iClk, iData, oDut);

		-- Enumerate with wrong UUID
		vSimState.bitErrorUuid := 1;
		pCheckSequence(cRSDP_ESC_ST_ENUM, vSimState, iClk, iData, oDut);
		vSimState.bitErrorUuid := 100;
		pCheckSequence(cRSDP_ESC_ST_ENUM, vSimState, iClk, iData, oDut);
		vSimState.bitErrorUuid := 128;
		pCheckSequence(cRSDP_ESC_ST_ENUM, vSimState, iClk, iData, oDut);

		-- Enumerate with masked UUID
		vSimState.uuidCmpBit := 100;
		vSimState.bitErrorUuid := 99;
		pCheckSequence(cRSDP_ESC_ST_ENUM, vSimState, iClk, iData, oDut);
		vSimState.bitErrorUuid := 100;
		pCheckSequence(cRSDP_ESC_ST_ENUM, vSimState, iClk, iData, oDut);
		vSimState.bitErrorUuid := 101;
		pCheckSequence(cRSDP_ESC_ST_ENUM, vSimState, iClk, iData, oDut);
		vSimState.bitErrorUuid := 102;
		pCheckSequence(cRSDP_ESC_ST_ENUM, vSimState, iClk, iData, oDut);

		vSimState.uuidCmpBit := 0;

		-- Assign a package ID (ASSIGN) WITHOUT bit error
		vSimState.pkgID := cPackageID;
		vSimState.dtmID := cDTM_ID;
		pCheckSequence(cRSDP_ESC_ST_ASSIGN, vSimState, iClk, iData, oDut);


		-- Assign with wrong UUID (use a different package ID that should never
		-- be accepted)
		vSimState.pkgID := cPackageID2;
		vSimState.bitErrorUuid := 1;
		pCheckSequence(cRSDP_ESC_ST_ASSIGN, vSimState, iClk, iData, oDut);
		vSimState.bitErrorUuid := 100;
		pCheckSequence(cRSDP_ESC_ST_ASSIGN, vSimState, iClk, iData, oDut);
		vSimState.bitErrorUuid := 128;
		pCheckSequence(cRSDP_ESC_ST_ASSIGN, vSimState, iClk, iData, oDut);

		-- Assign a Package ID with error in CRC
		vSimState.pkgID := not cPackageID;
		for i in 1 to 6 loop
			vSimState.bitErrorCrcParam := i;
			pCheckSequence(cRSDP_ESC_ST_ASSIGN, vSimState, iClk, iData, oDut);
		end loop;

		-- Check that DTM can still be reached by the first package ID
		vSimState.pkgID := cPackageID;
		vSimState.escSelect(31 downto 16) := vSimState.pkgID;
		vSimState.escSelect(15 downto  0) := cDTM_ID;
		pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);

		-- Assign the package ID (ASSIGN) again (should not be needed, but avoids
		-- follow-up errors)
		pCheckSequence(cRSDP_ESC_ST_ASSIGN, vSimState, iClk, iData, oDut);

		-- Use assigned Package ID to do stuff
		vSimState.escSelect(31 downto 16) := vSimState.pkgID;
		vSimState.dtmID := cDTM_ID;
		vSimState.escSelect(15 downto  0) := cDTM_ID;
		pCheckSequence(cRSDP_ESC_ST_DISABLE, vSimState, iClk, iData, oDut);
		pCheckSequence(cRSDP_ESC_ST_JTAG,    vSimState, iClk, iData, oDut);
		pCheckSequence(cRSDP_ESC_ST_FAST,    vSimState, iClk, iData, oDut);
		pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);
		pCheckSequence(cRSDP_ESC_ST_RTNS,    vSimState, iClk, iData, oDut);

		-- add extra 128 '1' bits to see if this also works correctly
		vSimState.injectBitError := 10128;
		pCheckSequence(cRSDP_ESC_ST_FAST,    vSimState, iClk, iData, oDut);

		-- Try second DTM
		vSimState.dtmID := cDTM_ID2;
		vSimState.escSelect(15 downto  0) := cDTM_ID2;
		pCheckSequence(cRSDP_ESC_ST_FAST,    vSimState, iClk, iData, oDut2);
		pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut2);
		pCheckSequence(cRSDP_ESC_ST_RTNS,    vSimState, iClk, iData, oDut2);

		-- Use wrong DTM ID (flip each bit once)
		for i in 0 to 15 loop
			vSimState.escSelect(15 downto  0) := cDTM_ID;
			vSimState.escSelect(i) := not cDTM_ID(i);

			vSimState.dtmID := cDTM_ID;
			pCheckSequence(cRSDP_ESC_ST_FAST,    vSimState, iClk, iData, oDut);
			pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);

			vSimState.dtmID := cDTM_ID2;
			pCheckSequence(cRSDP_ESC_ST_FAST,    vSimState, iClk, iData, oDut2);
			pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut2);
		end loop;

		-- Use wrong package ID (flip each bit once)
		for i in 0 to 15 loop
			vSimState.escSelect(31 downto 16) := vSimState.pkgID;
			vSimState.escSelect(i+16) := not vSimState.pkgID(i);

			vSimState.dtmID := cDTM_ID;
			vSimState.escSelect(15 downto  0) := cDTM_ID;
			pCheckSequence(cRSDP_ESC_ST_FAST,    vSimState, iClk, iData, oDut);
			pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);

			vSimState.dtmID := cDTM_ID2;
			vSimState.escSelect(15 downto  0) := cDTM_ID2;
			pCheckSequence(cRSDP_ESC_ST_FAST,    vSimState, iClk, iData, oDut2);
			pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut2);
		end loop;

		-- Write modified package ID via external interface
		vSimState.pkgID := not vSimState.pkgID;
		wait until rising_edge(wClkSys);
		wPkgIDWr <= '1' after 2 ns;
		wPkgIDData <= vSimState.pkgID after 2 ns;
		wait until rising_edge(wClkSys);
		wPkgIDWr <= '0' after 2 ns;


		-- Use modified package ID and check if that worked
		vSimState.escSelect(31 downto 16) := vSimState.pkgID;
		vSimState.dtmID := cDTM_ID;
		vSimState.escSelect(15 downto  0) := cDTM_ID;
		pCheckSequence(cRSDP_ESC_ST_FAST,    vSimState, iClk, iData, oDut);
		pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);
		pCheckSequence(cRSDP_ESC_ST_RTNS,    vSimState, iClk, iData, oDut);

		vSimState.dtmID := cDTM_ID2;
		vSimState.escSelect(15 downto  0) := cDTM_ID2;
		pCheckSequence(cRSDP_ESC_ST_FAST,    vSimState, iClk, iData, oDut2);
		pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut2);
		pCheckSequence(cRSDP_ESC_ST_RTNS,    vSimState, iClk, iData, oDut2);


		-- Use package ID == 0
		vSimState.escSelect(31 downto 16) := X"0000";
		vSimState.dtmID := cDTM_ID;
		vSimState.escSelect(15 downto  0) := cDTM_ID;
		pCheckSequence(cRSDP_ESC_ST_FAST,    vSimState, iClk, iData, oDut);
		pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);

		vSimState.dtmID := cDTM_ID2;
		vSimState.escSelect(15 downto  0) := cDTM_ID2;
		vSimState.escSelect(31 downto 16) := X"0000";
		pCheckSequence(cRSDP_ESC_ST_FAST,    vSimState, iClk, iData, oDut2);
		pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut2);

		-- Prepare to check standalone operation
		wPkgIDMatchGate <= '0';
		vSimState.dtmID := cDTM_ID2;
		vSimState.pkgID := (others => '0');

		-- These broadcast enables should succeed
		vSimState.escSelect(15 downto  0) := cDTM_ID2;
		vSimState.escSelect(31 downto 16) := X"0000";
		pCheckSequence(cRSDP_ESC_ST_FAST,    vSimState, iClk, iData, oDut2);
		pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut2);

		-- Using any other package ID should fail
		vSimState.escSelect(15 downto  0) := cDTM_ID2;
		vSimState.escSelect(31 downto 16) := X"0001";
		pCheckSequence(cRSDP_ESC_ST_FAST,    vSimState, iClk, iData, oDut2);
		pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut2);

		-- Restore normal two-DTM operation
		wPkgIDMatchGate <= '1';
		vSimState.pkgID := not cPackageID;

		-- back to correct package ID/DTM ID

		vSimState.escSelect(31 downto 16) := vSimState.pkgID;
		vSimState.dtmID := cDTM_ID;
		vSimState.escSelect(15 downto  0) := cDTM_ID;

		-- UNKNOWN should go to DISABLED
		pCheckSequence(X"12",                vSimState, iClk, iData, oDut);

		-- Here: We should be in DISABLED state.
		-- check bit errors in RANDOM field
		for i in 1 to 32 loop
			vSimState.bitErrorRandom := i;
			pCheckSequence(cRSDP_ESC_ST_ROBUST, vSimState, iClk, iData, oDut);
			vSimState.bitErrorRandom := i;
			pCheckSequence(cRSDP_ESC_ST_FAST, vSimState, iClk, iData, oDut);
		end loop;

		-- Check CRC errors over ST field
		for i in 1 to 6 loop
			vSimState.bitErrorCrcSt := i;
			pCheckSequence(cRSDP_ESC_ST_ROBUST, vSimState, iClk, iData, oDut);
			vSimState.bitErrorCrcSt := i;
			pCheckSequence(cRSDP_ESC_ST_FAST, vSimState, iClk, iData, oDut);
		end loop;

		-- Check CRC errors over PARAMETER
		for i in 1 to 6 loop
			vSimState.bitErrorCrcParam := i;
			pCheckSequence(cRSDP_ESC_ST_ROBUST, vSimState, iClk, iData, oDut);
			vSimState.bitErrorCrcParam := i;
			pCheckSequence(cRSDP_ESC_ST_FAST, vSimState, iClk, iData, oDut);
		end loop;

		-- To check LINE bit error detection:
		-- Try to send ENABLE-ROBUST with a bit error
		-- None of these should succeed.
		-- Only 79 1 bits in a row (first 1 bit missing)
		vSimState.injectBitError := 1;
		pCheckSequence(cRSDP_ESC_ST_ROBUST, vSimState, iClk, iData, oDut);
		vSimState.injectBitError := 41;
		pCheckSequence(cRSDP_ESC_ST_ROBUST, vSimState, iClk, iData, oDut);
		-- Only 79 1 bits in a row (last 1 bit missing)
		-- and error in start of sequence
		for i in 80 to 84 loop
			vSimState.injectBitError := i;
			pCheckSequence(cRSDP_ESC_ST_ROBUST, vSimState, iClk, iData, oDut);
		end loop;

		for i in 1 to 9 loop
			-- i 1..9 : error in RANDOM/ST or CRC
			vSimState.injectBitError := i*7 + 81;
			pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);
		end loop;

		vSimState.injectBitError := 152;
		pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);

		-- Bit ERROR in 1st JTAG_END
		for i in 153 to 155 loop
			vSimState.injectBitError := i;
			pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);
		end loop;

		-- Wrong JTAG_RESUME[0]
		vSimState.injectBitError := 156;
		pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);

		-- Wrong JTAG_RESUME[1]
		vSimState.injectBitError := 157;
		pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);

		for i in 1 to 8 loop
			-- i 1..8 : error in SELECT or CRC
			vSimState.injectBitError := i*7 + 151;
			pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);
		end loop;

		-- CRC Error in CRC[5] bit
		vSimState.injectBitError := 208;
		pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);

		-- Bit ERROR in 2nd JTAG_END
		for i in 210 to 211 loop
			vSimState.injectBitError := i;
			pCheckSequence(cRSDP_ESC_ST_ROBUST,  vSimState, iClk, iData, oDut);
		end loop;

		pReportErrors(vSimState);
		wEndSim <= true;
		wait;
	end process;

end architecture;
