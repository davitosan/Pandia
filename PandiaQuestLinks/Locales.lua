-- Locale strings for Pandia Quest Links. enUS is the fallback.

local L = {}
PandiaQuestLinksLocale = L

local locale = GetLocale()

L.FAILED = "Failed"
L.READY = "Ready to turn in"
L.ON_QUEST = "You are on this quest"
L.COMPLETED = "Completed"
L.NONE = "Not on this quest"

L.OPTIONS_TITLE = "Pandia Quest Links"
L.SECTION_LAUNCHER = "Minimap"
L.SHOW_MINIMAP = "Display %s minimap button."
L.SHOW_COMPARTMENT = "Enable Blizzard Addon Compartment integration."
L.RESET_MINIMAP = "Reset minimap button position."
L.TIP_MINIMAP_BUTTON = "Left-click to open options. Drag to move."
L.COL_ENABLE = "On"
L.COL_TEXT = "Text"
L.COL_COLOR = "Color"
L.LABEL_FAILED = "Failed"
L.LABEL_READY = "Ready to turn in"
L.LABEL_ON_QUEST = "On quest"
L.LABEL_COMPLETED = "Completed"
L.LABEL_NONE = "No status"
L.RESET = "Reset defaults"
L.SECTION_STATUS = "Status text"
L.OPTIONS_BLURB = "Choose a page on the left: Status text or Minimap."

if locale == "deDE" then
	L.FAILED, L.READY, L.ON_QUEST, L.COMPLETED, L.NONE =
		"Fehlgeschlagen", "Abgabebereit", "Du bist auf dieser Quest", "Abgeschlossen", "Nicht auf dieser Quest"
	L.COL_ENABLE, L.COL_TEXT, L.COL_COLOR = "An", "Text", "Farbe"
	L.LABEL_FAILED, L.LABEL_READY, L.LABEL_ON_QUEST, L.LABEL_COMPLETED, L.LABEL_NONE =
		"Fehlgeschlagen", "Abgabebereit", "Auf Quest", "Abgeschlossen", "Kein Status"
	L.RESET = "Standard"
	L.SECTION_STATUS = "Statustext"
	L.OPTIONS_BLURB = "Wähle links eine Seite: Statustext oder Minimap."
elseif locale == "esES" or locale == "esMX" then
	L.FAILED, L.READY, L.ON_QUEST, L.COMPLETED, L.NONE =
		"Fallida", "Lista para entregar", "Estás en esta misión", "Completada", "No estás en esta misión"
	L.COL_ENABLE, L.COL_TEXT, L.COL_COLOR = "Sí", "Texto", "Color"
	L.LABEL_FAILED, L.LABEL_READY, L.LABEL_ON_QUEST, L.LABEL_COMPLETED, L.LABEL_NONE =
		"Fallida", "Lista para entregar", "En misión", "Completada", "Sin estado"
	L.RESET = "Restablecer"
	L.SECTION_STATUS = "Texto de estado"
	L.OPTIONS_BLURB = "Elige una página a la izquierda: Texto de estado o Minimap."
elseif locale == "frFR" then
	L.FAILED, L.READY, L.ON_QUEST, L.COMPLETED, L.NONE =
		"Échouée", "Prête à être rendue", "Vous êtes sur cette quête", "Terminée", "Pas sur cette quête"
	L.COL_ENABLE, L.COL_TEXT, L.COL_COLOR = "Oui", "Texte", "Couleur"
	L.LABEL_FAILED, L.LABEL_READY, L.LABEL_ON_QUEST, L.LABEL_COMPLETED, L.LABEL_NONE =
		"Échouée", "Prête à rendre", "Sur la quête", "Terminée", "Aucun statut"
	L.RESET = "Réinitialiser"
	L.SECTION_STATUS = "Texte de statut"
	L.OPTIONS_BLURB = "Choisissez une page à gauche : Texte de statut ou Minimap."
elseif locale == "itIT" then
	L.FAILED, L.READY, L.ON_QUEST, L.COMPLETED, L.NONE =
		"Fallita", "Pronta per la consegna", "Sei in questa missione", "Completata", "Non in questa missione"
	L.COL_ENABLE, L.COL_TEXT, L.COL_COLOR = "Sì", "Testo", "Colore"
	L.LABEL_FAILED, L.LABEL_READY, L.LABEL_ON_QUEST, L.LABEL_COMPLETED, L.LABEL_NONE =
		"Fallita", "Pronta", "In missione", "Completata", "Nessuno stato"
	L.RESET = "Predefiniti"
	L.SECTION_STATUS = "Testo di stato"
	L.OPTIONS_BLURB = "Scegli una pagina a sinistra: Testo di stato o Minimap."
elseif locale == "ptBR" then
	L.FAILED, L.READY, L.ON_QUEST, L.COMPLETED, L.NONE =
		"Fracassada", "Pronta para entregar", "Você está nesta missão", "Concluída", "Não está nesta missão"
	L.COL_ENABLE, L.COL_TEXT, L.COL_COLOR = "Sim", "Texto", "Cor"
	L.LABEL_FAILED, L.LABEL_READY, L.LABEL_ON_QUEST, L.LABEL_COMPLETED, L.LABEL_NONE =
		"Fracassada", "Pronta", "Na missão", "Concluída", "Sem status"
	L.RESET = "Redefinir"
	L.SECTION_STATUS = "Texto de status"
	L.OPTIONS_BLURB = "Escolha uma página à esquerda: Texto de status ou Minimap."
elseif locale == "ruRU" then
	L.FAILED, L.READY, L.ON_QUEST, L.COMPLETED, L.NONE =
		"Провален", "Можно сдать", "Вы выполняете это задание", "Выполнено", "Не на этом задании"
	L.COL_ENABLE, L.COL_TEXT, L.COL_COLOR = "Вкл", "Текст", "Цвет"
	L.LABEL_FAILED, L.LABEL_READY, L.LABEL_ON_QUEST, L.LABEL_COMPLETED, L.LABEL_NONE =
		"Провален", "Можно сдать", "На задании", "Выполнено", "Без статуса"
	L.RESET = "Сброс"
	L.SECTION_STATUS = "Текст статуса"
	L.OPTIONS_BLURB = "Выберите страницу слева: Текст статуса или Minimap."
elseif locale == "koKR" then
	L.FAILED, L.READY, L.ON_QUEST, L.COMPLETED, L.NONE =
		"실패", "완료 가능", "진행 중인 퀘스트", "완료", "진행하지 않음"
	L.COL_ENABLE, L.COL_TEXT, L.COL_COLOR = "사용", "텍스트", "색상"
	L.LABEL_FAILED, L.LABEL_READY, L.LABEL_ON_QUEST, L.LABEL_COMPLETED, L.LABEL_NONE =
		"실패", "완료 가능", "진행 중", "완료", "상태 없음"
	L.RESET = "초기화"
	L.SECTION_STATUS = "상태 텍스트"
	L.OPTIONS_BLURB = "왼쪽에서 페이지를 선택하세요: 상태 텍스트, Minimap."
elseif locale == "zhCN" then
	L.FAILED, L.READY, L.ON_QUEST, L.COMPLETED, L.NONE =
		"失败", "可交还", "正在进行此任务", "已完成", "未接此任务"
	L.COL_ENABLE, L.COL_TEXT, L.COL_COLOR = "启用", "文字", "颜色"
	L.LABEL_FAILED, L.LABEL_READY, L.LABEL_ON_QUEST, L.LABEL_COMPLETED, L.LABEL_NONE =
		"失败", "可交还", "进行中", "已完成", "无状态"
	L.RESET = "恢复默认"
	L.SECTION_STATUS = "状态文字"
	L.OPTIONS_BLURB = "在左侧选择页面：状态文字或 Minimap。"
elseif locale == "zhTW" then
	L.FAILED, L.READY, L.ON_QUEST, L.COMPLETED, L.NONE =
		"失敗", "可回報", "正在進行此任務", "已完成", "未接此任務"
	L.COL_ENABLE, L.COL_TEXT, L.COL_COLOR = "啟用", "文字", "顏色"
	L.LABEL_FAILED, L.LABEL_READY, L.LABEL_ON_QUEST, L.LABEL_COMPLETED, L.LABEL_NONE =
		"失敗", "可回報", "進行中", "已完成", "無狀態"
	L.RESET = "恢復預設"
	L.SECTION_STATUS = "狀態文字"
	L.OPTIONS_BLURB = "在左側選擇頁面：狀態文字或 Minimap。"
end
