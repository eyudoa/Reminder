;===============================================================================
; 工作生活APP（Reminder） — 個人專用本機程式（AutoIt3）
; 版本：v1.0.2
;
; 功能：
;   1. 任務計劃：新增任務、設定提醒時間（HH:MM，24小時制，留空=不提醒）
;   2. 查看任務：瀏覽全部任務、刪除任務
;   3. F11 鍵切換全屏 / 視窗模式
;   4. 背景每 10 秒偵測提醒時間，到點彈出右下角 Windows 系統桌面通知
;      （每個任務只提醒一次；程式關閉即停止偵測）
;   5. 三語介面：繁體中文 / English / 简体中文，選擇記在 語言設定.ini
;
; 資料：目標資料.ini（與本程式同一資料夾，不寫死任何磁碟路徑）
;
; v1.0.1 相對 v1.0.0 的修正（只修 bug，不新增功能）：
;   [1] 任務名稱含半形「|」會讓任務清單欄位錯亂 → 寫入前轉為全形「｜」
;   [2] 提醒時間輸入容錯：接受 9:30、09.30 等寫法，自動正規化為 09:30
;   [3] 新增任務時若提醒時間已過，原本會在 10 秒內誤彈提醒 → 改記為「已錯過」，不再誤報
;   [4] 同一輪偵測有多個任務到點時，通知會互相覆蓋只剩最後一個 → 合併為一則通知
;   [5] 未選取任務就按刪除時，錯誤訊息蓋掉「共 N 個任務」計數 → 改用訊息框提示
;   [6] F11 退出全屏時殘留 WS_POPUP 樣式，視窗可能還原成無邊框 → 還原時清除該樣式
;   [7] 視窗標題列與側邊欄底部加上版本號，方便確認執行的是哪一版
;
; v1.0.2 相對 v1.0.1 的修正（只修 bug，不新增功能）：
;   [8] 刪除任務後計數標籤被「已刪除任務（目前 N 個）」改寫，格式與清單不一致 → 不再覆寫，維持「共 N 個任務」
;   [9] 任務清單欄寬總和超出可視寬度，底部一直出現水平滾動條 → 重新配寬，滾動條消失
;   [10] 程式重啟後，INI 裡「今天已經過了卻還掛著待提醒」的任務永遠不會觸發也永遠不標記
;        → 啟動時掃描一次：時間已過（12 小時內）的待提醒任務記為「已錯過」
;   [11] 提醒時間輸入全形數字／全形冒號（０９：３０）一律被判格式錯誤 → 自動轉半形再正規化
;   [12] 同一份程式可以同時開多個，兩邊會各彈一次提醒、並同時覆寫同一個 INI → 加單一實例鎖
;
; 同屬 v1.0.2 的新增項目（語言切換，不改既有行為）：
;   [13] 三語介面：左側語言區固定列出「繁體中文 / English / 简体中文」三個選項，
;        點哪個就切哪個；選擇寫入 語言設定.ini（[設定] Language=zh-TW|en|zh-CN），下次啟動沿用
;   [14] 繁體中文：介面照常顯示繁體中文
;   [15] English：介面為正式英文（標題、側欄、表單、按鈕、清單欄頭、提示、右下角通知全英文）
;   [16] 简体中文：整蠱用 —— 介面上每一段文字都變成「正方形裡打叉」的方格，
;        只有語言選擇區本身照常顯示三種語言名稱；功能與資料完全不受影響，切回即恢復
;===============================================================================
#include <GUIConstantsEx.au3>
#include <WindowsConstants.au3>
#include <ListViewConstants.au3>
#include <GuiListView.au3>
#include <EditConstants.au3>
#include <ButtonConstants.au3>
#include <StaticConstants.au3>
#include <FileConstants.au3>
#include <Misc.au3>
#include <WinAPISysWin.au3>
#include <WinAPISysInternals.au3>
#include <WinAPIConstants.au3>

Global Const $APP_NAME = "工作生活APP"
Global Const $APP_VERSION = "1.0.2"

Global $sDataFile = @ScriptDir & "\目標資料.ini"
Global $sLangFile = @ScriptDir & "\語言設定.ini"

Global $hMain
Global $btnPlan, $btnView
Global $lblBrand, $lblVer, $lblLangCap
Global $radZh, $radEn, $radCn
Global $lblNameTitle, $inpName, $lblTimeTitle, $inpTime, $lblTimeHint, $btnAdd, $lblMsg
Global $grpTasks, $lstTasks, $btnDelete, $lblCount

Global $g_sLang = "zh-TW"
Global $g_aZh[32]
Global $g_aEn[32]

Global $iCurrentView = 1
Global $iTaskCount = 0
Global $aTaskIds[0]
Global $bFullscreen = False
Global $iPrevX, $iPrevY, $iPrevW, $iPrevH

_Main()

Func _Main()
	; [語言] 先讀語言設定與字串表，介面文字才不會先閃一下繁體再變
	_InitStrings()
	_LoadLang()

	; [v1.0.2] 單一實例鎖：避免同時開兩份，各彈一次提醒又一起覆寫同一個資料檔
	If _Singleton($APP_NAME, 1) = 0 Then
		MsgBox(0x40, $APP_NAME, _D(_S(30)))
		Return
	EndIf

	; 托盤圖示提示（通知彈窗由程式托盤發出）
	TraySetToolTip(_D(StringFormat(_S(0), $APP_VERSION)))

	; 建立資料檔（若不存在）
	If Not FileExists($sDataFile) Then
		IniWrite($sDataFile, "設定", "NextID", "1")
	EndIf

	$hMain = GUICreate(_D(StringFormat(_S(0), $APP_VERSION)), 760, 520)
	GUISetBkColor(0xF5F5F5, $hMain)

	;---------- 側邊欄 ----------
	$lblBrand = GUICtrlCreateLabel(_D(_S(1)), 18, 16, 110, 30)
	GUICtrlSetFont(-1, 14, 600)
	GUICtrlSetColor(-1, 0x1F6FB2)

	$btnPlan = GUICtrlCreateButton(_D(_S(2)), 12, 58, 128, 44)
	GUICtrlSetFont($btnPlan, 11, 600)
	$btnView = GUICtrlCreateButton(_D(_S(3)), 12, 110, 128, 44)
	GUICtrlSetFont($btnView, 11, 600)

	; [語言] 語言選擇：三個選項固定可見，本身永遠正常顯示（简体模式下也看得懂、點得回去）
	$lblLangCap = GUICtrlCreateLabel(_D(_S(4)), 18, 352, 120, 18)
	GUICtrlSetFont(-1, 8.5, 400)
	GUICtrlSetColor(-1, 0x909090)

	$radZh = GUICtrlCreateRadio("繁體中文", 14, 374, 126, 22)
	GUICtrlSetFont($radZh, 10, 400)
	$radEn = GUICtrlCreateRadio("English", 14, 398, 126, 22)
	GUICtrlSetFont($radEn, 10, 400)
	$radCn = GUICtrlCreateRadio("简体中文", 14, 422, 126, 22)
	GUICtrlSetFont($radCn, 10, 400)

	$lblVer = GUICtrlCreateLabel(_D(StringFormat(_S(5), $APP_VERSION)), 18, 480, 120, 18)
	GUICtrlSetFont(-1, 8.5, 400)
	GUICtrlSetColor(-1, 0x909090)

	GUICtrlCreateLabel("", 152, 8, 1, 504, $SS_SUNKEN)

	;---------- 任務計劃 檢視 ----------
	$lblNameTitle = GUICtrlCreateLabel(_D(_S(6)), 180, 62, 90, 22)
	$inpName = GUICtrlCreateInput("", 270, 58, 280, 26)
	$lblTimeTitle = GUICtrlCreateLabel(_D(_S(7)), 180, 102, 90, 22)
	$inpTime = GUICtrlCreateInput("", 270, 98, 120, 26)
	$lblTimeHint = GUICtrlCreateLabel(_D(_S(8)), 400, 102, 340, 22)
	GUICtrlSetColor($lblTimeHint, 0x808080)
	$btnAdd = GUICtrlCreateButton(_D(_S(9)), 270, 140, 120, 32)
	$lblMsg = GUICtrlCreateLabel("", 180, 196, 540, 48)

	;---------- 查看任務 檢視 ----------
	$grpTasks = GUICtrlCreateGroup(_D(_S(10)), 172, 40, 560, 432)
	$lstTasks = GUICtrlCreateListView(_D(_S(11)) & "|" & _D(_S(12)) & "|" & _D(_S(13)), 188, 66, 528, 340)
	_GUICtrlListView_SetColumnWidth($lstTasks, 0, 312)
	_GUICtrlListView_SetColumnWidth($lstTasks, 1, 104)
	_GUICtrlListView_SetColumnWidth($lstTasks, 2, 96)
	_GUICtrlListView_SetExtendedListViewStyle($lstTasks, $LVS_EX_FULLROWSELECT)
	$btnDelete = GUICtrlCreateButton(_D(_S(14)), 188, 424, 120, 28)
	$lblCount = GUICtrlCreateLabel("", 560, 428, 160, 22)
	GUICtrlCreateGroup("", -99, -99, 1, 1)

	_CheckLangRadios()

	_ShowView(1)

	GUISetState(@SW_SHOW, $hMain)

	AdlibRegister("_CheckReminders", 10000)
	AdlibRegister("_CheckF11", 200)

	; [v1.0.2] 啟動先掃一次：今天已經過去、卻還掛著「待提醒」的任務不會再自己觸發
	_MarkMissedOnStart()

	While 1
		Switch GUIGetMsg()
			Case $GUI_EVENT_CLOSE
				ExitLoop
			Case $btnPlan
				_ShowView(1)
			Case $btnView
				_ShowView(2)
			Case $btnAdd
				_AddTask()
			Case $btnDelete
				_DeleteTask()
			Case $radZh
				_SetLang("zh-TW")
			Case $radEn
				_SetLang("en")
			Case $radCn
				_SetLang("zh-CN")
		EndSwitch
	WEnd

	AdlibUnRegister("_CheckReminders")
	AdlibUnRegister("_CheckF11")
	GUIDelete($hMain)
EndFunc   ;==>_Main

;---------- 檢視切換 ----------
Func _ShowView($iView)
	$iCurrentView = $iView
	If $iView = 1 Then
		GUICtrlSetState($lblNameTitle, $GUI_SHOW)
		GUICtrlSetState($inpName, $GUI_SHOW)
		GUICtrlSetState($lblTimeTitle, $GUI_SHOW)
		GUICtrlSetState($inpTime, $GUI_SHOW)
		GUICtrlSetState($lblTimeHint, $GUI_SHOW)
		GUICtrlSetState($btnAdd, $GUI_SHOW)
		GUICtrlSetState($lblMsg, $GUI_SHOW)
		GUICtrlSetState($grpTasks, $GUI_HIDE)
		GUICtrlSetState($lstTasks, $GUI_HIDE)
		GUICtrlSetState($btnDelete, $GUI_HIDE)
		GUICtrlSetState($lblCount, $GUI_HIDE)
	Else
		GUICtrlSetState($lblNameTitle, $GUI_HIDE)
		GUICtrlSetState($inpName, $GUI_HIDE)
		GUICtrlSetState($lblTimeTitle, $GUI_HIDE)
		GUICtrlSetState($inpTime, $GUI_HIDE)
		GUICtrlSetState($lblTimeHint, $GUI_HIDE)
		GUICtrlSetState($btnAdd, $GUI_HIDE)
		GUICtrlSetState($lblMsg, $GUI_HIDE)
		GUICtrlSetState($grpTasks, $GUI_SHOW)
		GUICtrlSetState($lstTasks, $GUI_SHOW)
		GUICtrlSetState($btnDelete, $GUI_SHOW)
		GUICtrlSetState($lblCount, $GUI_SHOW)
		_RefreshList()
	EndIf
EndFunc   ;==>_ShowView

;---------- 提醒時間正規化（合法回傳 HH:MM，不合法回傳空字串） ----------
Func _NormalizeTime($sRaw)
	Local $s = StringStripWS($sRaw, 3)
	If $s = "" Then Return ""
	; [v1.0.2] 全形數字與全形標點一律先轉半形，否則「０９：３０」會被判格式錯誤
	Local $aFull[10] = ["０", "１", "２", "３", "４", "５", "６", "７", "８", "９"]
	For $i = 0 To 9
		$s = StringReplace($s, $aFull[$i], String($i))
	Next
	$s = StringReplace($s, "．", ":")
	$s = StringReplace($s, ".", ":")
	$s = StringReplace($s, "：", ":")
	If StringRegExp($s, "^\d{1,2}:\d{1,2}$") = 0 Then Return ""
	Local $aParts = StringSplit($s, ":")
	Local $iH = Int($aParts[1])
	Local $iM = Int($aParts[2])
	If $iH > 23 Or $iM > 59 Then Return ""
	Return StringFormat("%02d:%02d", $iH, $iM)
EndFunc   ;==>_NormalizeTime

;---------- 新增任務 ----------
Func _AddTask()
	Local $sName = StringStripWS(GUICtrlRead($inpName), 3)
	If $sName = "" Then
		GUICtrlSetData($lblMsg, _D(_S(15)))
		Return
	EndIf
	; [v1.0.1] 半形 | 是 ListView 的欄位分隔符，直接寫入會讓清單欄位錯亂
	$sName = StringReplace($sName, "|", "｜")

	Local $sTimeRaw = StringStripWS(GUICtrlRead($inpTime), 3)
	Local $sTime = ""
	If $sTimeRaw <> "" Then
		$sTime = _NormalizeTime($sTimeRaw)
		If $sTime = "" Then
			GUICtrlSetData($lblMsg, _D(_S(16)))
			Return
		EndIf
	EndIf

	; [v1.0.1] 新增時若時間已過，記為「已錯過」，避免 10 秒內立刻誤彈提醒
	Local $sNow = StringFormat("%02d:%02d", Int(@HOUR), Int(@MIN))
	Local $sStatus = "待提醒"
	Local $bMissed = False
	If $sTime <> "" And $sTime < $sNow Then
		$sStatus = "已錯過"
		$bMissed = True
	EndIf

	Local $iNext = Int(IniRead($sDataFile, "設定", "NextID", "1"))
	Local $sSection = "Task_" & $iNext
	IniWrite($sDataFile, $sSection, "Name", $sName)
	IniWrite($sDataFile, $sSection, "Time", $sTime)
	IniWrite($sDataFile, $sSection, "Status", $sStatus)
	IniWrite($sDataFile, "設定", "NextID", $iNext + 1)

	GUICtrlSetData($inpName, "")
	GUICtrlSetData($inpTime, "")
	If $sTime = "" Then
		GUICtrlSetData($lblMsg, _D(StringFormat(_S(17), $sName)))
	ElseIf $bMissed Then
		GUICtrlSetData($lblMsg, _D(StringFormat(_S(18), $sName, $sTime)))
	Else
		GUICtrlSetData($lblMsg, _D(StringFormat(_S(19), $sName, $sTime)))
	EndIf
EndFunc   ;==>_AddTask

;---------- 重新整理任務清單 ----------
Func _RefreshList()
	_GUICtrlListView_DeleteAllItems($lstTasks)
	ReDim $aTaskIds[0]
	$iTaskCount = 0
	Local $iNext = Int(IniRead($sDataFile, "設定", "NextID", "1"))
	For $i = 1 To $iNext - 1
		Local $sSection = "Task_" & $i
		Local $sName = IniRead($sDataFile, $sSection, "Name", "")
		If $sName = "" Then ContinueLoop
		Local $sTime = IniRead($sDataFile, $sSection, "Time", "")
		Local $sTimeShow = $sTime
		If $sTimeShow = "" Then $sTimeShow = _S(20)
		Local $sStatus = IniRead($sDataFile, $sSection, "Status", "待提醒")
		ReDim $aTaskIds[$iTaskCount + 1]
		$aTaskIds[$iTaskCount] = $sSection
		_GUICtrlListView_AddItem($lstTasks, _D($sName))
		_GUICtrlListView_AddSubItem($lstTasks, $iTaskCount, _D($sTimeShow), 1)
		_GUICtrlListView_AddSubItem($lstTasks, $iTaskCount, _D(_StatusText($sStatus)), 2)
		$iTaskCount += 1
	Next
	GUICtrlSetData($lblCount, _D(StringFormat(_S(21), $iTaskCount)))
EndFunc   ;==>_RefreshList

;---------- 狀態值（存在 INI 的是固定中文，顯示才翻） ----------
Func _StatusText($sStatus)
	Switch $sStatus
		Case "已提醒"
			Return _S(24)
		Case "已錯過"
			Return _S(25)
		Case Else
			Return _S(23)
	EndSwitch
EndFunc   ;==>_StatusText

;---------- 刪除任務 ----------
Func _DeleteTask()
	Local $sSel = _GUICtrlListView_GetSelectedIndices($lstTasks)
	If $sSel = "" Then
		; [v1.0.1] 原本直接寫進計數標籤，會把「共 N 個任務」蓋掉且不復原
		MsgBox(0x30, _D($APP_NAME), _D(_S(22)))
		Return
	EndIf
	Local $iItem = Int($sSel)
	If $iItem < 0 Or $iItem >= UBound($aTaskIds) Then Return
	Local $sSection = $aTaskIds[$iItem]
	If $sSection = "" Then Return
	IniDelete($sDataFile, $sSection)
	; [v1.0.2] _RefreshList 已經會更新「共 N 個任務」，不再另外覆寫計數標籤
	_RefreshList()
EndFunc   ;==>_DeleteTask

;---------- 啟動掃描：把今天已過、仍掛待提醒的任務標為「已錯過」 ----------
Func _MarkMissedOnStart()
	Local $iNext = Int(IniRead($sDataFile, "設定", "NextID", "1"))
	Local $iNow = Int(@HOUR) * 60 + Int(@MIN)
	Local $iChanged = 0
	For $i = 1 To $iNext - 1
		Local $sSection = "Task_" & $i
		Local $sName = IniRead($sDataFile, $sSection, "Name", "")
		If $sName = "" Then ContinueLoop
		Local $sTime = IniRead($sDataFile, $sSection, "Time", "")
		If $sTime = "" Then ContinueLoop
		If IniRead($sDataFile, $sSection, "Status", "待提醒") <> "待提醒" Then ContinueLoop
		Local $aParts = StringSplit($sTime, ":")
		If $aParts[0] < 2 Then ContinueLoop
		Local $iTask = Int($aParts[1]) * 60 + Int($aParts[2])
		Local $iDiff = $iNow - $iTask
		; 過 1 分鐘到 12 小時 → 今天的時間已經過了，記為已錯過
		; 超過 12 小時 → 視為「今晚還沒到」，保持待提醒
		If $iDiff > 0 And $iDiff <= 720 Then
			IniWrite($sDataFile, $sSection, "Status", "已錯過")
			$iChanged += 1
		EndIf
	Next
	If $iChanged > 0 And $iCurrentView = 2 Then _RefreshList()
EndFunc   ;==>_MarkMissedOnStart

;---------- 背景偵測提醒（每 10 秒） ----------
Func _CheckReminders()
	Local $iNext = Int(IniRead($sDataFile, "設定", "NextID", "1"))
	Local $sNow = StringFormat("%02d:%02d", Int(@HOUR), Int(@MIN))
	Local $aDueNames[0]
	Local $aDueTimes[0]
	Local $bChanged = False
	For $i = 1 To $iNext - 1
		Local $sSection = "Task_" & $i
		Local $sName = IniRead($sDataFile, $sSection, "Name", "")
		If $sName = "" Then ContinueLoop
		Local $sTime = IniRead($sDataFile, $sSection, "Time", "")
		Local $sStatus = IniRead($sDataFile, $sSection, "Status", "待提醒")
		If $sTime <> "" And $sStatus = "待提醒" And $sNow >= $sTime Then
			ReDim $aDueNames[UBound($aDueNames) + 1]
			ReDim $aDueTimes[UBound($aDueTimes) + 1]
			$aDueNames[UBound($aDueNames) - 1] = $sName
			$aDueTimes[UBound($aDueTimes) - 1] = $sTime
			IniWrite($sDataFile, $sSection, "Status", "已提醒")
			$bChanged = True
		EndIf
	Next
	If UBound($aDueNames) > 0 Then _FireNotification($aDueNames, $aDueTimes, $sNow)
	If $bChanged And $iCurrentView = 2 Then _RefreshList()
EndFunc   ;==>_CheckReminders

;---------- 彈出系統桌面通知（原生托盤通知，右下角系統彈窗，同進程、無外部依賴） ----------
Func _FireNotification($aNames, $aTimes, $sNow)
	If UBound($aNames) = 1 Then
		; TrayTip(主要文字, 次要文字, 顯示秒數, 圖示類型 1=資訊)
		TrayTip(_D(StringFormat(_S(26), $aNames[0])), _D(StringFormat(_S(27), $sNow, $aTimes[0])), 10, 1)
		Return
	EndIf
	; [v1.0.1] 多個任務同時到點時合併為一則，避免後一則蓋掉前一則
	Local $sList = ""
	For $i = 0 To UBound($aNames) - 1
		If $sList <> "" Then $sList &= _S(31)
		$sList &= $aNames[$i]
	Next
	TrayTip(_D(StringFormat(_S(28), UBound($aNames))), _D(StringFormat(_S(29), $sNow, $sList)), 10, 1)
EndFunc   ;==>_FireNotification

;---------- F11 全屏切換 ----------
Func _CheckF11()
	If _IsPressed("7A") And WinActive($hMain) Then
		_ToggleFullscreen()
		While _IsPressed("7A")
			Sleep(50)
		WEnd
	EndIf
EndFunc   ;==>_CheckF11

Func _ToggleFullscreen()
	Local $iStyle = _WinAPI_GetWindowLong($hMain, $GWL_STYLE)
	If Not $bFullscreen Then
		Local $aPos = WinGetPos($hMain)
		$iPrevX = $aPos[0]
		$iPrevY = $aPos[1]
		$iPrevW = $aPos[2]
		$iPrevH = $aPos[3]
		$iStyle = BitOR(BitAND($iStyle, BitNOT(BitOR($WS_CAPTION, $WS_THICKFRAME))), $WS_POPUP)
		_WinAPI_SetWindowLong($hMain, $GWL_STYLE, $iStyle)
		_WinAPI_SetWindowPos($hMain, 0, 0, 0, @DesktopWidth, @DesktopHeight, 0x0020) ; SWP_FRAMECHANGED
		$bFullscreen = True
	Else
		; [v1.0.1] 先清掉全屏時加上的 WS_POPUP，否則還原後可能變成無邊框視窗
		$iStyle = BitAND($iStyle, BitNOT($WS_POPUP))
		$iStyle = BitOR(BitOR($iStyle, $WS_CAPTION), $WS_THICKFRAME)
		_WinAPI_SetWindowLong($hMain, $GWL_STYLE, $iStyle)
		; [v1.0.2] 原本少了 $hAfter 參數，旗標被當成 0，還原時其實沒有回到原來的位置與大小
		_WinAPI_SetWindowPos($hMain, 0, $iPrevX, $iPrevY, $iPrevW, $iPrevH, 0x0020)
		$bFullscreen = False
	EndIf
	GUISetState(@SW_SHOW, $hMain)
EndFunc   ;==>_ToggleFullscreen

;===============================================================================
;  語言層
;
;  介面文字全部集中在 _InitStrings() 的兩張表（繁體 / English），索引 0–31。
;  简体中文不放獨立字表：它是「繁體字串換成等長方格叉」的整蠱模式，
;  由 _D() 統一在輸出前轉換，所以简体模式下每個字都變成「正方形裡打叉」。
;
;  語言選擇區（左側三個選項）不經過 _D()，三種模式下都正常顯示語言名稱，
;  所以在简体模式裡也點得回去。
;
;  選擇寫在同目錄 語言設定.ini（[設定] Language=zh-TW|en|zh-CN），下次啟動沿用。
;===============================================================================

Func _InitStrings()
	Local $zh[32] = [ _
			"工作生活APP v%s", _
			"工作生活", _
			"任務計劃", _
			"查看任務", _
			"語言", _
			"v%s", _
			"任務名稱：", _
			"提醒時間：", _
			"格式 HH:MM（24小時制），留空 = 不提醒", _
			"新增任務", _
			"全部任務", _
			"任務名稱", _
			"提醒時間", _
			"狀態", _
			"刪除任務", _
			"請先輸入任務名稱。", _
			"提醒時間格式不正確，請用 HH:MM（例如 14:30），或留空不提醒。", _
			"已新增任務：「%s」（未設定提醒時間）", _
			"已新增任務：「%s」，提醒時間 %s 已過，本次不提醒。", _
			"已新增任務：「%s」，提醒時間 %s", _
			"無", _
			"共 %d 個任務", _
			"請先選取要刪除的任務。", _
			"待提醒", _
			"已提醒", _
			"已錯過", _
			"任務提醒：%s", _
			"時間到！現在 %s（設定 %s）", _
			"任務提醒：%d 個任務時間到", _
			"現在 %s：%s", _
			"程式已經在執行中，請看工作列上既有的視窗。", _
			"、" _
			]

	Local $en[32] = [ _
			"WorkLife Reminder v%s", _
			"Work && Life", _
			"Plan Tasks", _
			"View Tasks", _
			"Language", _
			"v%s", _
			"Task name:", _
			"Remind at:", _
			"HH:MM (24-hour). Leave blank for no reminder.", _
			"Add Task", _
			"All Tasks", _
			"Task", _
			"Time", _
			"Status", _
			"Delete", _
			"Please enter a task name first.", _
			"Invalid time. Use HH:MM (for example 14:30), or leave it blank.", _
			"Added ""%s"" (no reminder time).", _
			"Added ""%s"". The time %s has already passed, so no reminder today.", _
			"Added ""%s"" at %s.", _
			"None", _
			"Total: %d", _
			"Select a task to delete first.", _
			"Pending", _
			"Notified", _
			"Missed", _
			"Reminder: %s", _
			"Time is up! It is %s now (set for %s).", _
			"Reminder: %d tasks are due", _
			"Now %s: %s", _
			"The program is already running. Check its window on the taskbar.", _
			", " _
			]

	$g_aZh = $zh
	$g_aEn = $en
EndFunc   ;==>_InitStrings

; 取原始字串（不轉方格）
Func _S($iIdx)
	If $iIdx < 0 Or $iIdx > 31 Then Return ""
	If $g_sLang = "en" Then Return $g_aEn[$iIdx]
	Return $g_aZh[$iIdx]
EndFunc   ;==>_S

; 介面輸出：简体模式下把整段文字換成等長方格叉
Func _D($sText)
	If $g_sLang <> "zh-CN" Then Return $sText
	Return _BoxText($sText)
EndFunc   ;==>_D

; 把一段文字換成等長的方格叉（上限 60 個）
Func _BoxText($sText)
	If $sText = "" Then Return ""
	Local $iLen = StringLen($sText)
	If $iLen > 60 Then $iLen = 60
	Local $sBox = ""
	Local $i
	For $i = 1 To $iLen
		$sBox &= "☒"
	Next
	Return $sBox
EndFunc   ;==>_BoxText

Func _LoadLang()
	Local $s = StringStripWS(IniRead($sLangFile, "設定", "Language", "zh-TW"), 3)
	If $s = "en" Then
		$g_sLang = "en"
	ElseIf $s = "zh-CN" Or $s = "cn" Or $s = "zh_CN" Then
		$g_sLang = "zh-CN"
	Else
		$g_sLang = "zh-TW"
	EndIf
EndFunc   ;==>_LoadLang

Func _SaveLang()
	IniWrite($sLangFile, "設定", "Language", $g_sLang)
EndFunc   ;==>_SaveLang

; 點選項就切語言
Func _SetLang($sLang)
	If $sLang = $g_sLang Then
		_CheckLangRadios()
		Return
	EndIf
	$g_sLang = $sLang
	_SaveLang()
	_ApplyLang()
EndFunc   ;==>_SetLang

; 讓三個選項的勾選狀態跟目前語言一致
Func _CheckLangRadios()
	GUICtrlSetState($radZh, $GUI_UNCHECKED)
	GUICtrlSetState($radEn, $GUI_UNCHECKED)
	GUICtrlSetState($radCn, $GUI_UNCHECKED)
	Switch $g_sLang
		Case "en"
			GUICtrlSetState($radEn, $GUI_CHECKED)
		Case "zh-CN"
			GUICtrlSetState($radCn, $GUI_CHECKED)
		Case Else
			GUICtrlSetState($radZh, $GUI_CHECKED)
	EndSwitch
EndFunc   ;==>_CheckLangRadios

; 切換語言後整份介面重刷（含視窗標題、清單欄頭、清單內容、托盤提示）
Func _ApplyLang()
	WinSetTitle($hMain, "", _D(StringFormat(_S(0), $APP_VERSION)))
	TraySetToolTip(_D(StringFormat(_S(0), $APP_VERSION)))

	GUICtrlSetData($lblBrand, _D(_S(1)))
	GUICtrlSetData($btnPlan, _D(_S(2)))
	GUICtrlSetData($btnView, _D(_S(3)))
	GUICtrlSetData($lblLangCap, _D(_S(4)))
	GUICtrlSetData($lblVer, _D(StringFormat(_S(5), $APP_VERSION)))

	GUICtrlSetData($lblNameTitle, _D(_S(6)))
	GUICtrlSetData($lblTimeTitle, _D(_S(7)))
	GUICtrlSetData($lblTimeHint, _D(_S(8)))
	GUICtrlSetData($btnAdd, _D(_S(9)))
	GUICtrlSetData($lblMsg, "")

	GUICtrlSetData($grpTasks, _D(_S(10)))
	GUICtrlSetData($btnDelete, _D(_S(14)))
	_GUICtrlListView_SetColumn($lstTasks, 0, _D(_S(11)))
	_GUICtrlListView_SetColumn($lstTasks, 1, _D(_S(12)))
	_GUICtrlListView_SetColumn($lstTasks, 2, _D(_S(13)))

	_CheckLangRadios()
	If $iCurrentView = 2 Then _RefreshList()
EndFunc   ;==>_ApplyLang