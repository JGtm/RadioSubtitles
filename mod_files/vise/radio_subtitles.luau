--!nolint
-- radio_subtitles.luau - GTA VI police-radio subtitles overlay + multi-language in-game menu.
--
-- Reads subtitle lines and available languages from radio_subtitles.asi via the
-- RSB1 mailbox page at 0x20000000000, and persists user settings via vise.storage.
--
-- Press INSERT in-game to open the settings menu (navigate with Up/Down/Left/Right).

local MOD_VERSION = "v1.1"

local FONT_SIZES = { 18, 22, 26, 30, 34, 38, 42, 46 }
local COLOR_LIST = {
    { key = "c_blue", r = 0.42, g = 0.80, b = 1.00 },
    { key = "c_white", r = 1.00, g = 1.00, b = 1.00 },
    { key = "c_yellow", r = 1.00, g = 0.88, b = 0.25 },
    { key = "c_cyan", r = 0.25, g = 0.96, b = 0.96 },
    { key = "c_green", r = 0.45, g = 0.95, b = 0.55 },
    { key = "c_orange", r = 1.00, g = 0.62, b = 0.22 },
}

local CONFIG = {
    r = 0.42, g = 0.80, b = 1.00, a = 1.0,
    outline = { r = 0.0, g = 0.0, b = 0.0, a = 0.95 },
    font = "fonts/subtitle_bold.ttf",
    font_size_idx = 3, -- 26 px
    x_frac = 0.50,
    y_frac = 0.855,
    max_width_frac = 0.78,
    bg_opacity = 0.0, -- default: NO background box (clean outlined text only)
    show_prefix = false,
    two_lines = true,
    -- true: lines go through the game's own subtitles, so size, font and
    -- background follow the game's settings. Position, size, color, background
    -- and two_lines above are then unused.
    game_style = false,
    all_radio = false, -- true: also the radio heard when the police are not after the player
    fade_in_s = 0.15,
    fade_out_s = 0.35,
    hold_after_s = 3.5,
    hold_max_s = 8.0,
    hold_per_char_s = 0.045,
    poll_ms = 90,
    police_only = true,
    -- Relevance filter (always ON): only subtitle when the police radio is
    -- relevant to the player (wanted level > 0 / active pursuit / search). The
    -- C++ gate only checks audibility, so ambient NPC dispatch lines (e.g.
    -- "Suspect is an asian female" from a random world incident) would also
    -- pass it and get subtitled even with zero stars.
    language = "auto",
    active_lang = "es-ES",
}

local MAILBOXES = { 0x20000000000, 0x20400000000, 0x20800000000 }
local MAGIC_RSB1 = 0x31425352 -- "RSB1"
local MAGIC_CFG1 = 0x31474643 -- "CFG1"
local MAGIC_RSB2 = 0x32425352 -- "RSB2" (lossless ring, ASI -> Luau)

type SubtitleEntry = {
    text: string,
    started_at: number,
    expires_at: number,
}

local mailbox_addr: number? = nil
local history: { SubtitleEntry } = {}
local font_cache: { [number]: any } = {}
local NOW = 0
local enabled = true
local last_seq = 0
local last_asi_cfg_seq = 0
local mailbox_seen = false
local misses = 0
local last_audible_log: boolean? = nil

local avail_langs: { string } = { "auto", "es-ES", "en-US" }
local lang_idx = 1
local color_preset_idx = 1
-- false: Insert / LB + D-pad down no longer open the settings page. Settings
-- then come only from the "radio_subtitles.set" event.
local menu_shortcut = true

-- Keyboard navigation while INSERT menu is open (zero mouse needed, zero ImGui widget conflicts)
local VK_UP = 0x26
local VK_DOWN = 0x28
local VK_LEFT = 0x25
local VK_RIGHT = 0x27
local VK_RETURN = 0x0D
local prev_keys: { [number]: boolean } = {}
local last_menu_time = -10.0
local kbd_sel = 1

local function key_just_pressed(vk: number): boolean
    if vise.input == nil or vise.input.is_key_down == nil then
        return false
    end
    local ok, down = pcall(vise.input.is_key_down, vk)
    local is_down = (ok and down == true)
    local was_down = (prev_keys[vk] == true)
    prev_keys[vk] = is_down
    return is_down and not was_down
end

-- Localized menu strings (follows active_lang, fallback: en)
local UI_STRINGS: { [string]: { [string]: string } } = {
    es = {
        game_style = "Estilo del juego",
        desc_game_style = "Usa los subtitulos del juego: el tamano y el fondo siguen sus ajustes.",
        all_radio = "Tambien sin busqueda",
        desc_all_radio = "Muestra tambien los avisos que se oyen cuando la policia no te busca.",
        title = "Radio Subtitles " .. MOD_VERSION .. " - Ajustes",
        hint = "Arriba/Abajo: elegir  |  Izq/Der: cambiar  |  Insert: cerrar",
        status_ok = "Estado: Conectado",
        status_wait = "Estado: Esperando radio_subtitles.asi...",
        enable = "Subtitulos activos",
        two_lines = "Mostrar 2 lineas",
        prefix = "Prefijo [RADIO]",
        lang_label = "Idioma",
        pos_x = "Posicion X",
        pos_y = "Posicion Y",
        font_sz = "Tamano letra",
        bg_op = "Fondo oscuro",
        off = "Sin fondo",
        color = "Color",
        c_blue = "Azul policia",
        c_white = "Blanco",
        c_yellow = "Amarillo",
        c_cyan = "Cian",
        c_green = "Verde",
        c_orange = "Naranja",
        reset = "Restablecer valores",
        sample = "Todas las unidades, sospechoso avistado en la zona.",
        tab_general = "General",
        tab_look = "Apariencia",
        status_label = "Estado",
        online = "Conectado",
        waiting = "Esperando radio_subtitles.asi...",
        test = "Probar subtitulo",
        desc_lang = "Auto detecta el idioma del juego o fuerza uno concreto.",
        desc_enable = "Activa o desactiva todos los subtitulos de la radio.",
        desc_two_lines = "Muestra hasta 2 lineas apiladas; la anterior queda atenuada.",
        desc_prefix = "Anade el prefijo [RADIO] delante de cada linea.",
        desc_pos = "Posicion horizontal y vertical del subtitulo en pantalla.",
        desc_font = "Tamano de la letra del subtitulo.",
        desc_bg = "Caja oscura detras del texto (0% = sin fondo).",
        desc_color = "Color del texto del subtitulo.",
        desc_test = "Muestra una linea de ejemplo con los ajustes actuales.",
        desc_reset = "Vuelve a los valores por defecto.",
        prefix_txt = "[RADIO] ",
    },
    en = {
        game_style = "Game subtitle style",
        desc_game_style = "Use the game's own subtitles: size and background follow its settings.",
        all_radio = "Even when not wanted",
        desc_all_radio = "Also show the radio you hear while the police are not after you.",
        title = "Radio Subtitles " .. MOD_VERSION .. " - Settings",
        hint = "Up/Down: select  |  Left/Right: change  |  Insert: close",
        status_ok = "Status: Connected",
        status_wait = "Status: Waiting for radio_subtitles.asi...",
        enable = "Subtitles enabled",
        two_lines = "Show 2 stacked lines",
        prefix = "[RADIO] prefix",
        lang_label = "Language",
        pos_x = "Position X",
        pos_y = "Position Y",
        font_sz = "Font size",
        bg_op = "Background box",
        off = "Off",
        color = "Color",
        c_blue = "Police Blue",
        c_white = "White",
        c_yellow = "Yellow",
        c_cyan = "Cyan",
        c_green = "Green",
        c_orange = "Orange",
        reset = "Reset defaults",
        sample = "All units, suspect spotted in the area.",
        tab_general = "General",
        tab_look = "Appearance",
        status_label = "Status",
        online = "Connected",
        waiting = "Waiting for radio_subtitles.asi...",
        test = "Preview subtitle",
        desc_lang = "Auto follows the game language or forces a specific one.",
        desc_enable = "Turn all police-radio subtitles on or off.",
        desc_two_lines = "Show up to 2 stacked lines; the previous one is dimmed.",
        desc_prefix = "Add the [RADIO] prefix in front of each line.",
        desc_pos = "Horizontal and vertical subtitle position on screen.",
        desc_font = "Subtitle font size.",
        desc_bg = "Dark box behind the text (0% = no background).",
        desc_color = "Subtitle text color.",
        desc_test = "Show a sample line with the current settings.",
        desc_reset = "Restore all settings to their defaults.",
        prefix_txt = "[RADIO] ",
    },
    fr = {
        game_style = "Style du jeu",
        desc_game_style = "Passe par les sous-titres du jeu : taille et fond suivent ses reglages.",
        all_radio = "Meme sans etre recherche",
        desc_all_radio = "Affiche aussi les messages entendus quand la police ne te cherche pas.",
        title = "Radio Subtitles " .. MOD_VERSION .. " - Parametres",
        hint = "Haut/Bas: choisir  |  Gauche/Droite: regler  |  Insert: fermer",
        status_ok = "Statut : Connecte",
        status_wait = "Statut : En attente de radio_subtitles.asi...",
        enable = "Sous-titres actifs",
        two_lines = "Afficher 2 lignes",
        prefix = "Prefixe [RADIO]",
        lang_label = "Langue",
        pos_x = "Position X",
        pos_y = "Position Y",
        font_sz = "Taille police",
        bg_op = "Fond sombre",
        off = "Sans fond",
        color = "Couleur",
        c_blue = "Bleu police",
        c_white = "Blanc",
        c_yellow = "Jaune",
        c_cyan = "Cyan",
        c_green = "Vert",
        c_orange = "Orange",
        reset = "Reinitialiser",
        sample = "À toutes les unités, suspect repéré dans le secteur.",
        tab_general = "General",
        tab_look = "Apparence",
        status_label = "Statut",
        online = "Connecte",
        waiting = "En attente de radio_subtitles.asi...",
        test = "Tester le sous-titre",
        desc_lang = "Auto suit la langue du jeu ou force une langue precise.",
        desc_enable = "Active ou desactive tous les sous-titres de la radio.",
        desc_two_lines = "Affiche jusqu'a 2 lignes empilees ; la precedente est attenuee.",
        desc_prefix = "Ajoute le prefixe [RADIO] devant chaque ligne.",
        desc_pos = "Position horizontale et verticale du sous-titre a l'ecran.",
        desc_font = "Taille de la police du sous-titre.",
        desc_bg = "Boite sombre derriere le texte (0% = sans fond).",
        desc_color = "Couleur du texte du sous-titre.",
        desc_test = "Affiche une ligne d'exemple avec les reglages actuels.",
        desc_reset = "Revenir aux valeurs par defaut.",
        prefix_txt = "[RADIO] ",
    },
    pt = {
        game_style = "Estilo do jogo",
        desc_game_style = "Usa as legendas do jogo: tamanho e fundo seguem as configuracoes dele.",
        all_radio = "Mesmo sem ser procurado",
        desc_all_radio = "Mostra tambem os avisos ouvidos quando a policia nao procura voce.",
        title = "Radio Subtitles " .. MOD_VERSION .. " - Configuracoes",
        hint = "Cima/Baixo: escolher  |  Esq/Dir: mudar  |  Insert: fechar",
        status_ok = "Status: Conectado",
        status_wait = "Status: Aguardando radio_subtitles.asi...",
        enable = "Legendas ativas",
        two_lines = "Mostrar 2 linhas",
        prefix = "Prefixo [RADIO]",
        lang_label = "Idioma",
        pos_x = "Posicao X",
        pos_y = "Posicao Y",
        font_sz = "Tamanho fonte",
        bg_op = "Fundo escuro",
        off = "Sem fundo",
        color = "Cor",
        c_blue = "Azul policia",
        c_white = "Branco",
        c_yellow = "Amarelo",
        c_cyan = "Ciano",
        c_green = "Verde",
        c_orange = "Laranja",
        reset = "Redefinir",
        sample = "Todas as unidades, suspeito avistado na area.",
        tab_general = "Geral",
        tab_look = "Aparencia",
        status_label = "Status",
        online = "Conectado",
        waiting = "Aguardando radio_subtitles.asi...",
        test = "Testar legenda",
        desc_lang = "Auto segue o idioma do jogo ou forca um idioma especifico.",
        desc_enable = "Ativa ou desativa todas as legendas da radio.",
        desc_two_lines = "Mostra ate 2 linhas empilhadas; a anterior fica esmaecida.",
        desc_prefix = "Adiciona o prefixo [RADIO] antes de cada linha.",
        desc_pos = "Posicao horizontal e vertical da legenda na tela.",
        desc_font = "Tamanho da fonte da legenda.",
        desc_bg = "Caixa escura atras do texto (0% = sem fundo).",
        desc_color = "Cor do texto da legenda.",
        desc_test = "Mostra uma linha de exemplo com os ajustes atuais.",
        desc_reset = "Volta aos valores padrao.",
        prefix_txt = "[RADIO] ",
    },
    de = {
        game_style = "Stil des Spiels",
        desc_game_style = "Nutzt die Untertitel des Spiels: Grosse und Hintergrund wie dort eingestellt.",
        all_radio = "Auch ohne Fahndung",
        desc_all_radio = "Zeigt auch den Funk, den man hort, wenn die Polizei dich nicht sucht.",
        title = "Radio Subtitles " .. MOD_VERSION .. " - Einstellungen",
        hint = "Hoch/Runter: wahlen  |  Links/Rechts: andern  |  Insert: zu",
        status_ok = "Status: Verbunden",
        status_wait = "Status: Warte auf radio_subtitles.asi...",
        enable = "Untertitel aktiv",
        two_lines = "2 Zeilen anzeigen",
        prefix = "Prafix [FUNK]",
        lang_label = "Sprache",
        pos_x = "Position X",
        pos_y = "Position Y",
        font_sz = "Schriftgrosse",
        bg_op = "Hintergrund",
        off = "Aus",
        color = "Farbe",
        c_blue = "Polizeiblau",
        c_white = "Weiss",
        c_yellow = "Gelb",
        c_cyan = "Cyan",
        c_green = "Grun",
        c_orange = "Orange",
        reset = "Zurucksetzen",
        sample = "Alle Einheiten, Verdachtiger im Gebiet gesichtet.",
        tab_general = "Allgemein",
        tab_look = "Aussehen",
        status_label = "Status",
        online = "Verbunden",
        waiting = "Warte auf radio_subtitles.asi...",
        test = "Untertitel testen",
        desc_lang = "Auto folgt der Spielsprache oder erzwingt eine bestimmte.",
        desc_enable = "Alle Funk-Untertitel ein- oder ausschalten.",
        desc_two_lines = "Bis zu 2 gestapelte Zeilen; die vorherige wird gedimmt.",
        desc_prefix = "Setzt das Prafix [FUNK] vor jede Zeile.",
        desc_pos = "Horizontale und vertikale Position des Untertitels.",
        desc_font = "Schriftgrosse des Untertitels.",
        desc_bg = "Dunkler Kasten hinter dem Text (0% = kein Hintergrund).",
        desc_color = "Textfarbe des Untertitels.",
        desc_test = "Beispielzeile mit den aktuellen Einstellungen anzeigen.",
        desc_reset = "Alle Einstellungen auf Standard zurucksetzen.",
        prefix_txt = "[FUNK] ",
    },
    it = {
        game_style = "Stile del gioco",
        desc_game_style = "Usa i sottotitoli del gioco: dimensione e sfondo seguono le sue impostazioni.",
        all_radio = "Anche se non ricercato",
        desc_all_radio = "Mostra anche i messaggi che senti quando la polizia non ti cerca.",
        title = "Radio Subtitles " .. MOD_VERSION .. " - Impostazioni",
        hint = "Su/Giu: scegli  |  Sin/Des: cambia  |  Insert: chiudi",
        status_ok = "Stato: Connesso",
        status_wait = "Stato: In attesa di radio_subtitles.asi...",
        enable = "Sottotitoli attivi",
        two_lines = "Mostra 2 righe",
        prefix = "Prefisso [RADIO]",
        lang_label = "Lingua",
        pos_x = "Posizione X",
        pos_y = "Posizione Y",
        font_sz = "Dimensione",
        bg_op = "Sfondo scuro",
        off = "Senza sfondo",
        color = "Colore",
        c_blue = "Blu polizia",
        c_white = "Bianco",
        c_yellow = "Giallo",
        c_cyan = "Ciano",
        c_green = "Verde",
        c_orange = "Arancione",
        reset = "Ripristina",
        sample = "A tutte le unita, sospetto avvistato in zona.",
        tab_general = "Generale",
        tab_look = "Aspetto",
        status_label = "Stato",
        online = "Connesso",
        waiting = "In attesa di radio_subtitles.asi...",
        test = "Prova sottotitolo",
        desc_lang = "Auto segue la lingua del gioco o ne forza una specifica.",
        desc_enable = "Attiva o disattiva tutti i sottotitoli della radio.",
        desc_two_lines = "Mostra fino a 2 righe impilate; la precedente e attenuata.",
        desc_prefix = "Aggiunge il prefisso [RADIO] prima di ogni riga.",
        desc_pos = "Posizione orizzontale e verticale del sottotitolo sullo schermo.",
        desc_font = "Dimensione del carattere del sottotitolo.",
        desc_bg = "Riquadro scuro dietro il testo (0% = senza sfondo).",
        desc_color = "Colore del testo del sottotitolo.",
        desc_test = "Mostra una riga di esempio con le impostazioni attuali.",
        desc_reset = "Ripristina tutte le impostazioni predefinite.",
        prefix_txt = "[RADIO] ",
    },
}

local function ui_t(): { [string]: string }
    local prefix = string.lower(string.sub(CONFIG.active_lang or "en", 1, 2))
    return UI_STRINGS[prefix] or UI_STRINGS["en"]
end

local function current_font_px(): number
    return FONT_SIZES[CONFIG.font_size_idx] or 26
end

local function apply_color_idx(idx: number)
    color_preset_idx = math.clamp(idx, 1, #COLOR_LIST)
    local c = COLOR_LIST[color_preset_idx]
    CONFIG.r, CONFIG.g, CONFIG.b = c.r, c.g, c.b
end

local function save_storage()
    if vise.storage == nil or vise.storage.set == nil then
        return
    end
    pcall(vise.storage.set, "rs_x", tostring(CONFIG.x_frac))
    pcall(vise.storage.set, "rs_y", tostring(CONFIG.y_frac))
    pcall(vise.storage.set, "rs_fidx", tostring(CONFIG.font_size_idx))
    pcall(vise.storage.set, "rs_bg", tostring(CONFIG.bg_opacity))
    pcall(vise.storage.set, "rs_cidx", tostring(color_preset_idx))
    pcall(vise.storage.set, "rs_2l", if CONFIG.two_lines then "1" else "0")
    pcall(vise.storage.set, "rs_pre", if CONFIG.show_prefix then "1" else "0")
    pcall(vise.storage.set, "rs_en", if enabled then "1" else "0")
    pcall(vise.storage.set, "rs_game", if CONFIG.game_style then "1" else "0")
    pcall(vise.storage.set, "rs_all", if CONFIG.all_radio then "1" else "0")
    pcall(vise.storage.set, "rs_key", if menu_shortcut then "1" else "0")
    pcall(vise.storage.set, "rs_lang", CONFIG.language)
end

local function load_storage()
    if vise.storage == nil or vise.storage.get == nil then
        return
    end
    local function get_num(k: string): number?
        local ok, v = pcall(vise.storage.get, k)
        if ok and v ~= nil then
            return tonumber(v)
        end
        return nil
    end
    local x = get_num("rs_x"); if x then CONFIG.x_frac = math.clamp(x, 0.10, 0.90) end
    local y = get_num("rs_y"); if y then CONFIG.y_frac = math.clamp(y, 0.05, 0.95) end
    local fi = get_num("rs_fidx"); if fi then CONFIG.font_size_idx = math.clamp(math.floor(fi), 1, #FONT_SIZES) end
    local bg = get_num("rs_bg"); if bg then CONFIG.bg_opacity = math.clamp(bg, 0.0, 0.85) end
    local ci = get_num("rs_cidx"); if ci then apply_color_idx(math.floor(ci)) end
    local tl = get_num("rs_2l"); if tl ~= nil then CONFIG.two_lines = (tl ~= 0) end
    local pr = get_num("rs_pre"); if pr ~= nil then CONFIG.show_prefix = (pr ~= 0) end
    -- Legacy rs_aud* relevance-toggle keys are intentionally ignored: the
    -- relevance filter is always ON and no longer has a menu switch.
    local en = get_num("rs_en"); if en ~= nil then enabled = (en ~= 0) end
    local gs = get_num("rs_game"); if gs ~= nil then CONFIG.game_style = (gs ~= 0) end
    local ar = get_num("rs_all"); if ar ~= nil then CONFIG.all_radio = (ar ~= 0) end
    local mk = get_num("rs_key"); if mk ~= nil then menu_shortcut = (mk ~= 0) end
    local ok_l, lv = pcall(vise.storage.get, "rs_lang")
    if ok_l and type(lv) == "string" and lv ~= "" then
        CONFIG.language = lv
    end
end

local function read_cstr(buf: buffer, off: number, maxlen: number): string
    local raw = buffer.readstring(buf, off, maxlen)
    local z = string.find(raw, "\0", 1, true)
    if z then
        return string.sub(raw, 1, z - 1)
    end
    return raw
end

local function parse_csv(s: string): { string }
    local out: { string } = {}
    for item in string.gmatch(s, "[^,]+") do
        if item ~= "" then
            table.insert(out, item)
        end
    end
    if #out == 0 then
        return { "auto", "es-ES", "en-US" }
    end
    return out
end

local function sync_lang_index()
    for i, code in ipairs(avail_langs) do
        if code == CONFIG.language then
            lang_idx = i
            return
        end
    end
    lang_idx = 1
end

-- Lines for the game's own subtitles wait here for the next script tick, where
-- vise.subtitle may be called.
type GameLine = { text: string, hold: number }
local game_queue: { GameLine } = {}
local game_handle: number? = nil
local game_text, game_until = "", 0
-- Two messages can start in the same second: each one stays at least this long.
local GAME_MIN_S = 2.0
local game_next = 0

local function has_game_subtitles(): boolean
    local api = (vise :: any).subtitle
    return api ~= nil and api.show ~= nil and api.clear ~= nil
end

local function queue_game_line(text: string, hold: number)
    if #game_queue < 8 then
        table.insert(game_queue, { text = text, hold = hold })
    end
end

local function clear_game_line()
    game_queue = {}
    if game_handle ~= nil then
        pcall((vise :: any).subtitle.clear, game_handle)
        game_handle = nil
    end
    game_text, game_until = "", 0
    game_next = 0
end

local function overlay_line(text: string, hold: number)
    table.insert(history, {
        text = text,
        started_at = NOW,
        expires_at = NOW + hold,
    })
    local max_keep = if CONFIG.two_lines then 2 else 1
    while #history > max_keep do
        table.remove(history, 1)
    end
end

local function flush_game_lines()
    if #game_queue == 0 then
        return
    end
    if not enabled then
        game_queue = {}
        return
    end
    if NOW < game_next then
        return
    end
    local line = table.remove(game_queue, 1)
    if line ~= nil then
        if line.text ~= game_text or NOW >= game_until then
            local prefix = if CONFIG.show_prefix then ui_t().prefix_txt else ""
            local ok, handle = pcall((vise :: any).subtitle.show, prefix .. line.text, math.floor(line.hold * 1000))
            if ok and type(handle) == "number" and handle ~= 0 then
                game_handle, game_text, game_until = handle, line.text, NOW + line.hold
                game_next = NOW + GAME_MIN_S
            else
                -- Refused by the game: draw the line ourselves.
                overlay_line(line.text, line.hold)
            end
        end
    end
end

local function push_line(text: string, log_it: boolean?)
    if log_it ~= false then
        vise.log("radio_subtitles: " .. text)
    end
    local hold = math.clamp(CONFIG.hold_after_s + #text * CONFIG.hold_per_char_s, CONFIG.hold_after_s, CONFIG.hold_max_s)
    if CONFIG.game_style and has_game_subtitles() then
        queue_game_line(text, hold)
        return
    end
    if #history > 0 and history[#history].text == text then
        history[#history].expires_at = NOW + hold
        return
    end
    overlay_line(text, hold)
end

-- The relevance filter must not remove a preview: the player is usually not
-- wanted while changing the settings.
local PREVIEW_S = 8.0
local preview_until = 0

local function clear_history()
    if NOW >= preview_until then
        history = {}
        clear_game_line()
    end
end

local function show_preview()
    local tr = ui_t()
    local sample = if CONFIG.active_lang == "ru-RU"
        then "Всем экипажам, подозреваемый замечен в этом районе."
        else tr.sample
    clear_game_line()
    history = {}
    preview_until = NOW + PREVIEW_S
    if CONFIG.game_style and has_game_subtitles() then
        queue_game_line(sample, PREVIEW_S)
        return
    end
    history = {
        {
            text = sample,
            started_at = NOW - CONFIG.fade_in_s,
            expires_at = preview_until,
        },
    }
end

-- VISE builds with a Latin-1 atlas need aliases for Cyrillic. Keep actual
-- history, log and translation strings UTF-8. Only adapt the draw buffer.
local function ru_display(text: string): string
    local result = string.gsub(text, "[\208\209][\128-\191]", function(pair)
        local a, b = string.byte(pair, 1, 2)
        local cp = (a - 192) * 64 + b - 128
        if cp == 1025 then return string.char(194,168) end
        if cp == 1105 then return string.char(194,184) end
        if cp >= 1040 and cp <= 1103 then return string.char(195,cp - 912) end
        return pair
    end)
    return result
end

local function get_font(px: number, ru: boolean?): number?
    local key = if ru then -px else px
    local cached = font_cache[key]
    if cached ~= nil then
        return cached or nil
    end
    local ok, loaded = pcall(vise.ui.load_font, if ru then "fonts/radio_ru.ttf" else CONFIG.font, px)
    if ok and loaded then
        font_cache[key] = loaded
        return loaded
    end
    if ru then
        font_cache[key] = false -- optional file: do not look for it every frame
    end
    return nil
end

-- Relevance filter mapped to the GTA 6 star system (investigated 19/12,
-- gameta.gg guide updated 2026-11-24):
--   WHITE stars  (wanted level): police see you and know who you are.
--   GRAY flashing (alert):      lost sight of you, still searching.
--   RED stars:                  escaped but they have your description
--                               (icons under the stars: outfit/face/vehicle).
--   No stars + no incident:     ambient NPC dispatch -> filtered out.
--   Max level is 6 stars (not 5). Wanted level > 0 covers white AND red.
--   Zone alert after escaping is covered by the 45s recent_seen window.
-- Returns (relevant, reason). `reason` is a short diagnostic string logged to
-- vise.log on state changes (used to verify each native check live).
local function radio_relevance(): (boolean, string)
    if CONFIG.all_radio then
        return true, "all_radio"
    end
    -- Relevance mode (always ON): only show subtitles when the police radio
    -- concerns the player. PLAYER::PLAYER_ID -> h returns an invalid handle in
    -- this build, so use PLAYER_PED_ID + handle_valid. If the context cannot
    -- be resolved, fall back PERMISSIVE (show) so the mod never goes fully
    -- silent (avoids an Error-1 style regression).
    local ok_ped, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
    if not ok_ped or ped == nil then
        return true, "permissive_no_ped"
    end
    local ok_hv, hv = pcall(vise.native.handle_valid, ped)
    if not ok_hv or hv ~= true then
        return true, "permissive_invalid_handle"
    end
    -- WHITE/RED stars: wanted level > 0 (police see you / have your
    -- description). Central dispatch is definitely audible.
    local ok_wl, wl = pcall(vise.native.call, "PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped)
    if ok_wl and type(wl) == "number" and wl > 0 then
        return true, "wanted=" .. tostring(wl)
    end
    -- Fallback: wanted score (same stars via a different native; guards
    -- against GET_PLAYER_WANTED_LEVEL misbehaving with a ped handle).
    local ok_ws, ws = pcall(vise.native.call, "LAW::GET_WANTED_SCORE", "h->i32", ped)
    if ok_ws and type(ws) == "number" and ws > 0 then
        return true, "score=" .. tostring(ws)
    end
    -- Player tied to an active wanted incident (covers the zone-alert state
    -- after escaping: the incident persists while the area stays on alert).
    local ok_inc, inc = pcall(vise.native.call, "LAW::_HAS_LAW_WANTED_INCIDENT_FOR_PED", "h,i32->b", ped, 0)
    if ok_inc and inc == true then
        return true, "incident"
    end
    -- GRAY flashing stars / active search: 0 wanted level but police are
    -- still working on the player. Pursuers assigned to the player.
    local ok_np, np = pcall(vise.native.call, "LAW::_GET_NUM_LAW_PURSUERS", "h->i32", ped)
    if ok_np and type(np) == "number" and np > 0 then
        return true, "pursuers=" .. tostring(np)
    end
    -- Law units aware of the player (ongoing search even without pursuers).
    local ok_aw, aw = pcall(vise.native.call, "LAW::_ARE_ANY_LAW_PEDS_AWARE_OF_PED", "h->b", ped)
    if ok_aw and aw == true then
        return true, "law_aware"
    end
    -- Active evasion state: police know the incident and are searching.
    local ok_ev, ev = pcall(vise.native.call, "LAW::_GET_EVASION_STATE_FOR_PED", "h,i32,b->i32", ped, 0, false)
    if ok_ev and type(ev) == "number" and ev > 0 then
        return true, "evasion=" .. tostring(ev)
    end
    -- Police spotted the player (recent dispatch / ongoing search).
    local ok_sp, sp = pcall(vise.native.call, "LAW::_GET_IS_PED_SPOTTED_BY_LAW", "h,i32->b", ped, 0)
    if ok_sp and sp == true then
        return true, "spotted"
    end
    -- Police lost track: GRAY flashing stars — the search in the zone is
    -- still active.
    local ok_lt, lt = pcall(vise.native.call, "LAW::_HAS_LAW_LOST_TRACK_OF_PED", "h->b", ped)
    if ok_lt and lt == true then
        return true, "lost_track"
    end
    -- Recently seen by law: RED-star / zone-alert window — a search that
    -- just ended (player abandoned the zone) is still relevant for a short
    -- window (Error 1: central with 0 stars right after losing the pursuers).
    -- Ambient NPC incidents do not reset this per-player timer, so it cannot
    -- leak ambient lines. NOTE: at game start the native returns 0.0 as a
    -- "never seen" sentinel (observed live 20:16: filter stuck ON and all
    -- ambient lines published), so require ts STRICTLY greater than 0.
    -- During a real pursuit the earlier checks (spotted/wanted/pursuers)
    -- already return true, so excluding 0.0 cannot cut an active chase.
    local ok_ts, ts = pcall(vise.native.call, "LAW::_GET_TIME_SINCE_LAST_SEEN_BY_LAW", "h,i32,b->f32", ped, 0, false)
    if ok_ts and type(ts) == "number" and ts > 0.0 and ts < 45.0 then
        return true, "recent_seen=" .. string.format("%.1f", ts)
    end
    return false, string.format(
        "none(wl=%s ok_wl=%s ws=%s ok_ws=%s inc=%s ok_inc=%s np=%s ok_np=%s aw=%s ok_aw=%s ev=%s ok_ev=%s)",
        tostring(wl), tostring(ok_wl), tostring(ws), tostring(ok_ws),
        tostring(inc), tostring(ok_inc), tostring(np), tostring(ok_np),
        tostring(aw), tostring(ok_aw), tostring(ev), tostring(ok_ev))
end

local function is_radio_audible(): boolean
    local audible = radio_relevance()
    return audible
end

-- Sort by message. A native plugin can read the game's own mark on each police
-- radio message and send the VISE event "radio_subtitles.message" when it starts:
--   mine   true: about the player, false: someone else's case, missing: unknown
-- Without these events, the relevance filter above decides, as before.
type Mark = { mine: boolean?, at: number }
type WaitingLine = { text: string, seq: number, key: number, table_id: number, police: boolean, at: number }
local MARK_LIFE_S = 1.5 -- two messages start more than 4 s apart
local MARK_WAIT_S = 0.6 -- the line can come a little before its mark
local marks: { Mark } = {}
local marks_live = false
local waiting: { WaitingLine } = {}

local function on_message_mark(p: any)
    if type(p) ~= "table" then
        return
    end
    if not marks_live then
        marks_live = true
        vise.log("radio_subtitles: sorting by message")
    end
    table.insert(marks, { mine = if type(p.mine) == "boolean" then p.mine else nil, at = NOW })
end

local function settle_lines()
    while #marks > 0 and NOW - marks[1].at > MARK_LIFE_S do
        table.remove(marks, 1)
    end
    while #waiting > 0 do
        local line = waiting[1]
        local mark = table.remove(marks, 1)
        if mark == nil and marks_live and not CONFIG.all_radio then
            if NOW - line.at < MARK_WAIT_S then
                return
            end
            marks_live = false -- the plugin has stopped: do not wait for it again
            vise.log("radio_subtitles: sorting by player state")
        end
        table.remove(waiting, 1)
        local show, by = nil, "message"
        if mark ~= nil and not CONFIG.all_radio then
            show = mark.mine
        end
        if show == nil then
            show, by = is_radio_audible(), "state"
        end
        if show then
            push_line(line.text, true)
            vise.log(string.format("radio_subtitles line seq=%d key=%08x table=%04x police=%s by=%s", line.seq, line.key, line.table_id, tostring(line.police), by))
        elseif by == "state" then
            -- Strict audible mode: drop lines the player cannot hear.
            clear_history()
        end
    end
end

local function read_mailbox(): (number?, string?, number?, number?, number?, boolean?)
    for _, addr in ipairs(MAILBOXES) do
        if mailbox_addr == nil or mailbox_addr == addr then
            local buf = vise.memory.read(addr, 0x480)
            if buf and buffer.readu32(buf, 0) == MAGIC_RSB1 then
                mailbox_addr = addr
                local hbuf = vise.memory.read(addr + 0x1000, 0x20)
                local has_rsb2 = (hbuf ~= nil) and (buffer.readu32(hbuf, 0) == MAGIC_RSB2)
                if buffer.readu32(buf, 0x300) == MAGIC_CFG1 then
                    local cseq = buffer.readu32(buf, 0x304)
                    if cseq ~= last_asi_cfg_seq then
                        last_asi_cfg_seq = cseq
                        local act_lang = read_cstr(buf, 0x354, 32)
                        local avail_str = read_cstr(buf, 0x374, 256)
                        if act_lang ~= "" then CONFIG.active_lang = act_lang end
                        if avail_str ~= "" then avail_langs = parse_csv(avail_str) end
                        sync_lang_index()
                    end
                end

                local seq = buffer.readu32(buf, 0x10)
                local len = buffer.readu32(buf, 0x14)
                local key = buffer.readu32(buf, 0x08)
                local table_id = buffer.readu32(buf, 0x18)
                local flags = buffer.readu32(buf, 0x1C)
                if len > 512 then
                    len = 512
                end
                local text = ""
                if len > 0 then
                    text = buffer.readstring(buf, 0x20, len)
                end
                return seq, text, key, table_id, flags, has_rsb2
            elseif mailbox_addr == addr then
                mailbox_addr = nil
            end
        end
    end
    return nil
end

-- Attach at the live edge. Each publication increments both head and seq.
-- The local cursor counts consumed publications modulo 2^32.
local ring_next: number? = nil
local U32 = 4294967296

local function drain_radio_ring()
    if mailbox_addr == nil then
        return
    end
    local hbuf = vise.memory.read(mailbox_addr + 0x1000, 0x20)
    if not hbuf or buffer.readu32(hbuf, 0) ~= MAGIC_RSB2 then
        return
    end
    local head = buffer.readu32(hbuf, 0x04)
    local slot_size = buffer.readu32(hbuf, 0x0C)
    local capacity = buffer.readu32(hbuf, 0x10)
    local ring_off = buffer.readu32(hbuf, 0x14)
    if capacity ~= 64 or slot_size ~= 0x220 or ring_off ~= 0x1020 then
        return
    end
    local cursor = ring_next
    if cursor == nil then
        ring_next = head
        last_seq = head
        vise.log("radio_subtitles: live cursor=" .. tostring(head))
        return
    end
    local pending = (head - cursor) % U32
    if pending > U32 / 2 then
        -- Producer restarted without a script reload.
        ring_next = head
        last_seq = head
        return
    end
    if pending > capacity then
        vise.log("radio_subtitles: ring overrun=" .. tostring(pending - capacity))
        cursor = (head - capacity) % U32
        pending = capacity
    end
    for _ = 1, pending do
        local sbuf = vise.memory.read(mailbox_addr + ring_off + (cursor % capacity) * slot_size, slot_size)
        if not sbuf then return end -- retry this publication next tick
        local seq = buffer.readu32(sbuf, 0x00)
        if seq ~= (cursor + 1) % U32 then return end
        cursor = seq
        ring_next = seq
        last_seq = seq
        local table_id = buffer.readu32(sbuf, 0x08)
        local flags = buffer.readu32(sbuf, 0x0C)
        local len = buffer.readu32(sbuf, 0x10)
        if len > 512 then
            len = 512
        end
        local text = ""
        if len > 0 then
            text = buffer.readstring(sbuf, 0x18, len)
        end
        if text ~= "" then
            local police = (flags or 0) % 2 == 1
            if not CONFIG.police_only or police then
                table.insert(waiting, { text = text, seq = seq, key = seq, table_id = table_id, police = police, at = NOW })
            end
        end
    end
end

local function wrap(text: string, max_w: number, fid: number?): { string }
    local words: { string } = {}
    for w in text:gmatch("%S+") do
        words[#words + 1] = w
    end
    local out: { string } = {}
    local cur = ""
    for _, w in ipairs(words) do
        local cand = if cur == "" then w else cur .. " " .. w
        local cw = vise.ui.measure_text(cand, fid)
        if cur ~= "" and cw > max_w then
            out[#out + 1] = cur
            cur = w
        else
            cur = cand
        end
    end
    if cur ~= "" then
        out[#out + 1] = cur
    end
    return out
end

local function reset_defaults()
    CONFIG.language = "auto"
    CONFIG.x_frac = 0.50
    CONFIG.y_frac = 0.855
    CONFIG.font_size_idx = 3 -- 26 px
    CONFIG.bg_opacity = 0.0 -- no background box
    CONFIG.show_prefix = false
    CONFIG.two_lines = true
    CONFIG.game_style = false
    CONFIG.all_radio = false
    apply_color_idx(1) -- Police Blue
    enabled = true
    sync_lang_index()
end

-- GTA VI-style settings page (VISE ui_kit, scripts/lib/ui_kit.luau).
-- Uses the game's own purple Settings-page look with tabs, switches, sliders
-- and button prompts. Falls back to the legacy ImGui window below when the
-- runner does not ship ui_kit.
local UI_KIT = nil
do
    local ok, kit = pcall(require, "ui_kit")
    if ok and type(kit) == "table"
        and type(kit.page) == "function"
        and type(kit.tick) == "function"
        and type(kit.open_with) == "function"
        and type(kit.is_open) == "function"
        and type(kit.toggle_open) == "function" then
        UI_KIT = kit
    end
end

local KIT: any = nil
if UI_KIT ~= nil then
    local tr0 = ui_t()
    local R: { [string]: any } = {}

    local function kit_lang_options(): { string }
        local out = {}
        for i, code in ipairs(avail_langs) do
            out[i] = if code == "auto"
                then "auto (" .. tostring(CONFIG.active_lang or "?") .. ")"
                else code
        end
        return out
    end

    local function kit_lang_index(): number
        for i, code in ipairs(avail_langs) do
            if code == CONFIG.language then
                return i
            end
        end
        return 1
    end

    local function kit_font_options(): { string }
        local out = {}
        for i, sz in ipairs(FONT_SIZES) do
            out[i] = string.format("%d px", sz)
        end
        return out
    end

    local function kit_color_options(): { string }
        local tr = ui_t()
        local out = {}
        for i, c in ipairs(COLOR_LIST) do
            out[i] = tr[c.key] or c.key
        end
        return out
    end

    local function kit_sync_rows()
        if R.lang == nil then
            return
        end
        R.lang.options = kit_lang_options()
        R.lang.index = kit_lang_index()
        R.x.value = math.clamp(math.floor(CONFIG.x_frac * 100 + 0.5), R.x.min, R.x.max)
        R.y.value = math.clamp(math.floor(CONFIG.y_frac * 100 + 0.5), R.y.min, R.y.max)
        R.font.index = math.clamp(math.floor(CONFIG.font_size_idx), 1, #FONT_SIZES)
        R.bg.value = math.clamp(math.floor(CONFIG.bg_opacity * 100 + 0.5), R.bg.min, R.bg.max)
        R.color.options = kit_color_options()
        R.color.index = math.clamp(color_preset_idx, 1, #COLOR_LIST)
        R.two_lines.value = CONFIG.two_lines == true
        R.prefix.value = CONFIG.show_prefix == true
        R.enable.value = enabled == true
        R.game_style.value = CONFIG.game_style == true
        R.all_radio.value = CONFIG.all_radio == true
        local tr = ui_t()
        R.status.text = if mailbox_seen then tr.online else tr.waiting
    end

    KIT = { page = nil :: any, rows = R, last_sig = "", was_open = false }

    KIT.refresh_labels = function()
        if KIT.page == nil or R.lang == nil then
            return
        end
        local tr = ui_t()
        KIT.page.title = "Radio Subtitles " .. MOD_VERSION
        if KIT.page.tabs[1] ~= nil then
            KIT.page.tabs[1].name = tr.tab_general
        end
        if KIT.page.tabs[2] ~= nil then
            KIT.page.tabs[2].name = tr.tab_look
        end
        R.lang.label = tr.lang_label
        R.lang.detail = { body = tr.desc_lang }
        R.enable.label = tr.enable
        R.enable.detail = { body = tr.desc_enable }
        R.game_style.label = tr.game_style
        R.game_style.detail = { body = tr.desc_game_style }
        R.all_radio.label = tr.all_radio
        R.all_radio.detail = { body = tr.desc_all_radio }
        R.two_lines.label = tr.two_lines
        R.two_lines.detail = { body = tr.desc_two_lines }
        R.prefix.label = tr.prefix
        R.prefix.detail = { body = tr.desc_prefix }
        R.x.label = tr.pos_x
        R.x.detail = { body = tr.desc_pos }
        R.y.label = tr.pos_y
        R.y.detail = { body = tr.desc_pos }
        R.font.label = tr.font_sz
        R.font.detail = { body = tr.desc_font }
        R.bg.label = tr.bg_op
        R.bg.detail = { body = tr.desc_bg }
        R.color.label = tr.color
        R.color.detail = { body = tr.desc_color }
        R.status.label = tr.status_label
        R.test.label = tr.test
        R.test.detail = { body = tr.desc_test }
        R.reset.label = tr.reset
        R.reset.detail = { body = tr.desc_reset }
    end

    -- Rows are plain tables owned by ui_kit; callbacks mirror every change to
    -- CONFIG + vise.storage (rs_* keys) so the async plugin and the HUD update
    -- live, exactly like the legacy menu did.
    R.lang = UI_KIT.choice(tr0.lang_label, kit_lang_options(), kit_lang_index(),
        function(_text: string, index: number)
            local code = avail_langs[index] or "auto"
            CONFIG.language = code
            if code ~= "auto" then
                CONFIG.active_lang = code
            end
            save_storage()
            show_preview()
        end, { id = "lang", detail = { body = tr0.desc_lang } })

    R.enable = UI_KIT.toggle(tr0.enable, enabled, function(v: boolean)
        enabled = v
        if not enabled then
            clear_game_line()
        end
        save_storage()
    end, { id = "enable", detail = { body = tr0.desc_enable } })

    R.game_style = UI_KIT.toggle(tr0.game_style, CONFIG.game_style, function(v: boolean)
        CONFIG.game_style = v
        save_storage()
        show_preview()
    end, { id = "game_style", detail = { body = tr0.desc_game_style } })
    R.all_radio = UI_KIT.toggle(tr0.all_radio, CONFIG.all_radio, function(v: boolean)
        CONFIG.all_radio = v
        save_storage()
    end, { id = "all_radio", detail = { body = tr0.desc_all_radio } })

    R.two_lines = UI_KIT.toggle(tr0.two_lines, CONFIG.two_lines, function(v: boolean)
        CONFIG.two_lines = v
        save_storage()
        show_preview()
    end, { id = "two_lines", detail = { body = tr0.desc_two_lines } })

    R.prefix = UI_KIT.toggle(tr0.prefix, CONFIG.show_prefix, function(v: boolean)
        CONFIG.show_prefix = v
        save_storage()
        show_preview()
    end, { id = "prefix", detail = { body = tr0.desc_prefix } })

    R.status = UI_KIT.info(tr0.status_label,
        if mailbox_seen then tr0.online else tr0.waiting, { id = "status" })

    R.test = UI_KIT.action(tr0.test, function()
        show_preview()
    end, { id = "test", detail = { body = tr0.desc_test } })

    R.reset = UI_KIT.action(tr0.reset, function()
        reset_defaults()
        save_storage()
        kit_sync_rows()
        KIT.refresh_labels()
        show_preview()
    end, { id = "reset", detail = { body = tr0.desc_reset } })

    R.x = UI_KIT.slider(tr0.pos_x, {
        id = "x", min = 10, max = 90, step = 1,
        value = math.floor(CONFIG.x_frac * 100 + 0.5),
        format = "%d%%", detail = { body = tr0.desc_pos },
    }, function(v: number)
        CONFIG.x_frac = math.clamp(v / 100, 0.10, 0.90)
        save_storage()
        show_preview()
    end)

    R.y = UI_KIT.slider(tr0.pos_y, {
        id = "y", min = 5, max = 95, step = 1,
        value = math.floor(CONFIG.y_frac * 100 + 0.5),
        format = "%d%%", detail = { body = tr0.desc_pos },
    }, function(v: number)
        CONFIG.y_frac = math.clamp(v / 100, 0.05, 0.95)
        save_storage()
        show_preview()
    end)

    R.font = UI_KIT.choice(tr0.font_sz, kit_font_options(), CONFIG.font_size_idx,
        function(_text: string, index: number)
            CONFIG.font_size_idx = math.clamp(index, 1, #FONT_SIZES)
            save_storage()
            show_preview()
        end, { id = "font", detail = { body = tr0.desc_font } })

    R.bg = UI_KIT.slider(tr0.bg_op, {
        id = "bg", min = 0, max = 85, step = 5,
        value = math.floor(CONFIG.bg_opacity * 100 + 0.5),
        format = "%.0f%%", detail = { body = tr0.desc_bg },
    }, function(v: number)
        CONFIG.bg_opacity = math.clamp(v / 100, 0.0, 0.85)
        save_storage()
        show_preview()
    end)

    R.color = UI_KIT.choice(tr0.color, kit_color_options(), color_preset_idx,
        function(_text: string, index: number)
            apply_color_idx(index)
            save_storage()
            show_preview()
        end, { id = "color", detail = { body = tr0.desc_color } })

    KIT.page = UI_KIT.page({
        title = "Radio Subtitles " .. MOD_VERSION,
        tabs = {
            { name = tr0.tab_general, rows = {
                R.lang, R.enable, R.all_radio, R.game_style, R.two_lines, R.prefix, R.status, R.test, R.reset,
            } },
            { name = tr0.tab_look, rows = {
                R.x, R.y, R.font, R.bg, R.color,
            } },
        },
    })

    -- UI.page/Pause.new normalize (copy) every row spec it is given, so the
    -- rows the page actually draws are new tables. Point R at those real rows
    -- by id; otherwise status/options/reset updates would only touch orphan
    -- copies and the page would keep its initial values forever.
    do
        local by_id: { [string]: any } = {}
        for _, tab in ipairs(KIT.page.tabs or {}) do
            local list = tab.list
            if list ~= nil and type(list.rows) == "table" then
                for _, r in ipairs(list.rows) do
                    if type(r) == "table" and type(r.id) == "string" then
                        by_id[r.id] = r
                    end
                end
            end
        end
        for key, row in pairs(R) do
            local id = type(row) == "table" and row.id or nil
            if id ~= nil and by_id[id] ~= nil then
                R[key] = by_id[id]
            end
        end
    end

    -- Not listed on the kit's Mods page (UI.register): that page opens with
    -- LB + RB, which the game uses to reach the items in the weapon wheel.
    UI_KIT.open_with(function()
        if menu_shortcut or UI_KIT.is_open(KIT.page) then
            UI_KIT.toggle_open(KIT.page)
        end
    end, { key = "INSERT", pad = { "LB", "DPAD_DOWN" } })
    KIT.sync = kit_sync_rows

    kit_sync_rows()
    KIT.refresh_labels()
    KIT.last_sig = table.concat(avail_langs, ",") .. "|" .. tostring(CONFIG.active_lang) .. "|" .. tostring(CONFIG.language)

    vise.on_tick(function(dt: number)
        if KIT.page == nil then
            return
        end
        local sig = table.concat(avail_langs, ",") .. "|" .. tostring(CONFIG.active_lang) .. "|" .. tostring(CONFIG.language)
        if sig ~= KIT.last_sig then
            KIT.last_sig = sig
            KIT.refresh_labels()
            R.lang.options = kit_lang_options()
            R.lang.index = kit_lang_index()
            R.color.options = kit_color_options()
            R.color.index = math.clamp(color_preset_idx, 1, #COLOR_LIST)
        end
        if KIT.page.is_open then
            local tr = ui_t()
            R.status.text = if mailbox_seen then tr.online else tr.waiting
            if R.enable.value ~= enabled then
                R.enable.value = enabled
            end
        end
        if KIT.page.is_open ~= KIT.was_open then
            KIT.was_open = KIT.page.is_open
            if KIT.page.is_open then
                KIT.refresh_labels()
                kit_sync_rows()
            end
        end
        UI_KIT.tick(dt)
    end)
end

if UI_KIT == nil then
    -- Legacy pure keyboard-driven settings window inside INSERT overlay (zero
    -- ImGui button/slider focus glitches), used only when the runner has no
    -- ui_kit library in scripts/lib.
    vise.ui.on_menu(function()
    last_menu_time = NOW
    local tr = ui_t()
    local cp = COLOR_LIST[color_preset_idx] or COLOR_LIST[1]
    local bg_str = if CONFIG.bg_opacity <= 0.01 then tr.off else string.format("%d%%", math.floor(CONFIG.bg_opacity * 100 + 0.5))

    local rows = {
        { tr.lang_label, "< " .. CONFIG.language .. " (" .. CONFIG.active_lang .. ") >" },
        { tr.pos_x, string.format("< %d%% >", math.floor(CONFIG.x_frac * 100 + 0.5)) },
        { tr.pos_y, string.format("< %d%% >", math.floor(CONFIG.y_frac * 100 + 0.5)) },
        { tr.font_sz, string.format("< %d px >", current_font_px()) },
        { tr.bg_op, "< " .. bg_str .. " >" },
        { tr.color, "< " .. tr[cp.key] .. " >" },
        { tr.two_lines, if CONFIG.two_lines then "< ON >" else "< OFF >" },
        { tr.prefix, if CONFIG.show_prefix then "< ON >" else "< OFF >" },
        { tr.enable, if enabled then "< ON >" else "< OFF >" },
        { tr.reset, "[Enter]" },
    }

    vise.ui.push_color("title_bg", 0.08, 0.18, 0.34, 0.96)
    vise.ui.push_color("border", 0.35, 0.72, 1.00, 0.85)

    vise.ui.window(tr.title, function()
        vise.ui.text(if mailbox_seen then tr.status_ok else tr.status_wait)
        vise.ui.text(tr.hint)
        vise.ui.separator()
        for i, r in ipairs(rows) do
            local prefix = if i == kbd_sel then ">> " else "   "
            vise.ui.text(string.format("%s%-24s %s", prefix, r[1] .. ":", r[2]))
        end
    end, {
        x = 40,
        y = 40,
        w = 430,
        h = 305,
        bg = { 0.06, 0.09, 0.15, 0.92 },
    })

    vise.ui.pop_color(2)
end)
end

local function handle_kbd_menu()
    if (NOW - last_menu_time) > 0.25 then
        return
    end
    local NUM_ROWS = 10
    if key_just_pressed(VK_UP) then
        kbd_sel -= 1
        if kbd_sel < 1 then kbd_sel = NUM_ROWS end
        return
    elseif key_just_pressed(VK_DOWN) then
        kbd_sel += 1
        if kbd_sel > NUM_ROWS then kbd_sel = 1 end
        return
    end

    local dir = 0
    if key_just_pressed(VK_LEFT) then dir = -1
    elseif key_just_pressed(VK_RIGHT) then dir = 1
    end
    local enter = key_just_pressed(VK_RETURN)
    if dir == 0 and not enter then
        return
    end

    local changed = false
    local preview = false
    if kbd_sel == 1 and dir ~= 0 then
        lang_idx += dir
        if lang_idx < 1 then lang_idx = #avail_langs end
        if lang_idx > #avail_langs then lang_idx = 1 end
        CONFIG.language = avail_langs[lang_idx]
        if CONFIG.language ~= "auto" then
            CONFIG.active_lang = CONFIG.language
        end
        changed = true; preview = true
    elseif kbd_sel == 2 and dir ~= 0 then
        CONFIG.x_frac = math.clamp(CONFIG.x_frac + dir * 0.025, 0.10, 0.90)
        changed = true; preview = true
    elseif kbd_sel == 3 and dir ~= 0 then
        CONFIG.y_frac = math.clamp(CONFIG.y_frac + dir * 0.025, 0.05, 0.95)
        changed = true; preview = true
    elseif kbd_sel == 4 and dir ~= 0 then
        CONFIG.font_size_idx = math.clamp(CONFIG.font_size_idx + dir, 1, #FONT_SIZES)
        changed = true; preview = true
    elseif kbd_sel == 5 and dir ~= 0 then
        local next_bg = CONFIG.bg_opacity + dir * 0.05
        if next_bg < 0.02 then next_bg = 0.0 end
        CONFIG.bg_opacity = math.clamp(next_bg, 0.0, 0.85)
        changed = true; preview = true
    elseif kbd_sel == 6 and dir ~= 0 then
        local next_c = color_preset_idx + dir
        if next_c < 1 then next_c = #COLOR_LIST end
        if next_c > #COLOR_LIST then next_c = 1 end
        apply_color_idx(next_c)
        changed = true; preview = true
    elseif kbd_sel == 7 then
        CONFIG.two_lines = not CONFIG.two_lines
        changed = true
    elseif kbd_sel == 8 then
        CONFIG.show_prefix = not CONFIG.show_prefix
        changed = true; preview = true
    elseif kbd_sel == 9 then
        enabled = not enabled
        if not enabled then
            clear_game_line()
        end
        changed = true
    elseif kbd_sel == 10 then
        reset_defaults()
        changed = true; preview = true
    end

    if preview then show_preview() end
    if changed then save_storage() end
end

local function entry_alpha(e: SubtitleEntry, is_older: boolean): number
    local age = NOW - e.started_at
    local rem = e.expires_at - NOW
    if rem <= 0 then return 0 end
    local a = 1.0
    if age < CONFIG.fade_in_s then
        a = math.clamp(age / CONFIG.fade_in_s, 0.0, 1.0)
    elseif rem < CONFIG.fade_out_s then
        a = math.clamp(rem / CONFIG.fade_out_s, 0.0, 1.0)
    end
    if is_older then
        a *= 0.62
    end
    return a
end

vise.ui.on_hud(function()
    if not enabled or #history == 0 then
        return
    end
    local active: { SubtitleEntry } = {}
    for _, e in ipairs(history) do
        if NOW < e.expires_at then
            table.insert(active, e)
        end
    end
    history = active
    if #active == 0 then
        return
    end

    local vw, vh = vise.ui.viewport_size()
    if vw <= 0 or vh <= 0 then
        return
    end
    -- Sizes are for a 1080-line picture, so the text keeps its share of the screen.
    local px = math.clamp(math.floor(current_font_px() * vh / 1080 + 0.5), 12, 128)
    local ru_font = if CONFIG.active_lang == "ru-RU" then get_font(px, true) else nil
    local fid = ru_font or get_font(px)
    local pushed = false
    if fid and vise.ui.push_font(fid) then
        pushed = true
    end

    local tr = ui_t()
    local prefix = if CONFIG.show_prefix then tr.prefix_txt else ""
    local max_w = vw * CONFIG.max_width_frac
    local line_h = px + 8

    type VisualLine = { text: string, width: number, alpha: number }
    local vlines: { VisualLine } = {}
    local max_line_w = 0.0
    local max_alpha = 0.0

    local start_idx = if CONFIG.two_lines then 1 else #active
    for idx = start_idx, #active do
        local e = active[idx]
        local is_older = (idx < #active)
        local a = entry_alpha(e, is_older)
        if a > 0.01 then
            if a > max_alpha then max_alpha = a end
            local label = prefix .. e.text
            local wrapped = wrap(if ru_font then ru_display(label) else label, max_w, fid)
            for _, ln in ipairs(wrapped) do
                local w = vise.ui.measure_text(ln, fid)
                if w > max_line_w then max_line_w = w end
                table.insert(vlines, { text = ln, width = w, alpha = a })
            end
        end
    end

    if #vlines > 0 then
        local total_h = #vlines * line_h
        local y0 = vh * CONFIG.y_frac - total_h / 2
        local cx = vw * CONFIG.x_frac

        -- Optional translucent backdrop (default 0.0 = OFF, clean outlined text only)
        if CONFIG.bg_opacity > 0.01 then
            local pad_x = 16
            local pad_y = 8
            local bx = math.clamp(cx - max_line_w / 2 - pad_x, 6, math.max(6, vw - max_line_w - pad_x * 2 - 6))
            local by = y0 - pad_y
            local bw = max_line_w + pad_x * 2
            local bh = total_h + pad_y * 2 - 4
            vise.ui.draw_rect(bx, by, bw, bh, 0.03, 0.05, 0.09, CONFIG.bg_opacity * max_alpha, 8.0)
        end

        local o = CONFIG.outline
        for i, vl in ipairs(vlines) do
            local x = math.clamp(cx - vl.width / 2, 12, math.max(12, vw - vl.width - 12))
            local y = y0 + (i - 1) * line_h
            local oa = o.a * vl.alpha
            -- Crisp dark outline + subtle drop shadow for maximum readability without a background box
            vise.ui.draw_text(x + 2, y + 3, vl.text, 0.0, 0.0, 0.0, 0.70 * vl.alpha, fid)
            for _, d in ipairs({ { -2, 0 }, { 2, 0 }, { 0, -2 }, { 0, 2 }, { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
                vise.ui.draw_text(x + d[1], y + d[2], vl.text, o.r, o.g, o.b, oa, fid)
            end
            vise.ui.draw_text(x, y, vl.text, CONFIG.r, CONFIG.g, CONFIG.b, CONFIG.a * vl.alpha, fid)
        end
    end

    if pushed then
        vise.ui.pop_font()
    end
end)

load_storage()

-- Settings from another mod (for example a native settings menu), over the VISE
-- event bus. Send "radio_subtitles.set" with any of these keys; missing or
-- invalid ones are left as they are:
--   enabled, prefix, menu_shortcut   boolean
--   game_style   boolean: use the game's own subtitles
--   all_radio    boolean: also show the radio when the police are not after the player
--   language     "auto" or a language pack code ("fr-FR")
-- "radio_subtitles.ready" is sent when this script starts, so that the other mod
-- knows when to send its values.
local function apply_external(p: any)
    if type(p) ~= "table" then
        return
    end
    local changed, look = false, false
    if type(p.enabled) == "boolean" and p.enabled ~= enabled then
        enabled = p.enabled
        if not enabled then
            clear_game_line()
        end
        changed = true
    end
    if type(p.menu_shortcut) == "boolean" and p.menu_shortcut ~= menu_shortcut then
        menu_shortcut = p.menu_shortcut
        changed = true
    end
    if type(p.all_radio) == "boolean" and p.all_radio ~= CONFIG.all_radio then
        CONFIG.all_radio = p.all_radio
        changed = true
    end
    if type(p.game_style) == "boolean" and p.game_style ~= CONFIG.game_style then
        CONFIG.game_style = p.game_style
        look = true
    end
    if type(p.prefix) == "boolean" and p.prefix ~= CONFIG.show_prefix then
        CONFIG.show_prefix = p.prefix
        look = true
    end
    local lang = p.language
    if type(lang) == "string" and lang ~= CONFIG.language
        and (lang == "auto" or string.match(lang, "^%a%a%-%a%a$") ~= nil) then
        CONFIG.language = lang
        if lang ~= "auto" then
            CONFIG.active_lang = lang
        end
        sync_lang_index()
        look = true
    end
    if not changed and not look then
        return
    end
    save_storage()
    if KIT ~= nil then
        KIT.sync()
    end
    if look and enabled then
        show_preview()
    end
end

if vise.events ~= nil and vise.events.on ~= nil and vise.events.emit ~= nil then
    pcall(vise.events.on, "radio_subtitles.set", apply_external)
    pcall(vise.events.on, "radio_subtitles.message", on_message_mark)
    pcall(vise.events.emit, "radio_subtitles.ready", { version = MOD_VERSION })
end

-- Fonts load on the first line drawn: the overlay is not up yet, and the size
-- depends on the picture height.
vise.log("radio_subtitles " .. MOD_VERSION .. " ready (font=" .. CONFIG.font .. ", menu: Insert/" .. (if UI_KIT ~= nil then "ui_kit" else "imgui") .. ")")

local audible_poll_t = 0.0
vise.on_tick(function(dt)
    NOW += dt
    if game_handle ~= nil and NOW >= game_until then
        game_handle = nil
    end
    flush_game_lines()
    if UI_KIT == nil then
        handle_kbd_menu()
    end
    audible_poll_t -= dt
    if audible_poll_t <= 0 then
        audible_poll_t = 0.5
        local audible, reason = radio_relevance()
        if last_audible_log ~= audible then
            last_audible_log = audible
            vise.log("radio_subtitles: audible_context=" .. tostring(audible) .. " (" .. reason .. ")")
        end
        -- Sorted by message, a line already shown stays until its own end.
        if not audible and not marks_live and (#history > 0 or game_handle ~= nil) then
            clear_history()
        end
    end
end)

vise.on_tick(function()
    while true do
        local seq, text, key, table_id, flags, has_rsb2 = read_mailbox()
        if seq == nil then
            misses += 1
            if misses == 5 and not mailbox_seen then
                vise.log("radio_subtitles: mailbox not found (install radio_subtitles.asi in plugins/)")
            end
        else
            if not mailbox_seen then
                mailbox_seen = true
                last_seq = seq -- RSB1 also starts at the current publication
                vise.log("radio_subtitles: bridge mailbox found")
            end
            if has_rsb2 then
                -- Once attached to RSB2, never double-consume the RSB1 mirror.
                drain_radio_ring()
            elseif ring_next == nil and seq ~= last_seq then
                last_seq = seq
                local police = (flags or 0) % 2 == 1
                if text ~= nil and text ~= "" and (not CONFIG.police_only or police) then
                    table.insert(waiting, { text = text, seq = seq, key = key or 0, table_id = table_id or 0, police = police, at = NOW })
                end
            end
            settle_lines()
        end
        vise.wait(CONFIG.poll_ms)
    end
end)
