import Foundation

// The texts of the ventoy.json editor, in English, Portuguese and Spanish side by side. Same rules as `L`
// (Sources/Core/Localization/L.swift): `LText` needs all three languages, arguments are Strings and the only
// placeholder is `%@`. Kept in its own file so the editor can grow without touching the main table.
//
// Use `LC.something.string` or `LC.something.format(a, b)`; the titles and hints of the "control" options are
// looked up with `LC.title(for:)` and `LC.hint(for:)`.

// `LC` reads like a namespace at every call site (LC.configSave.string), so it keeps its capitals, like `L`.
// swift-format-ignore: AlwaysUseLowerCamelCase
let LC = ConfigStrings()

struct ConfigStrings {
    // MARK: - Window

    let configTitle = LText(
        en: "Boot menu settings", pt: "Configurações do menu de boot", es: "Ajustes del menú de arranque")
    let configSubtitle = LText(
        en: "Edits ventoy/ventoy.json on the stick’s data partition. Ventoy reads it every time it boots.",
        pt: "Edita o ventoy/ventoy.json na partição de dados do pendrive. O Ventoy lê esse arquivo a cada boot.",
        es: "Edita ventoy/ventoy.json en la partición de datos de la unidad. Ventoy lo lee en cada arranque.")
    let configFile = LText(en: "File: %@", pt: "Arquivo: %@", es: "Archivo: %@")
    let configLoading = LText(en: "Reading the file…", pt: "Lendo o arquivo…", es: "Leyendo el archivo…")
    let configNoFile = LText(
        en: "This stick has no ventoy.json yet. Saving creates it.",
        pt: "Este pendrive ainda não tem ventoy.json. Salvar cria o arquivo.",
        es: "Esta unidad aún no tiene ventoy.json. Guardar lo crea.")
    let configInvalidTitle = LText(
        en: "This ventoy.json cannot be edited", pt: "Este ventoy.json não pode ser editado",
        es: "Este ventoy.json no se puede editar")
    let configInvalidNote = LText(
        en:
            "BootStick will not touch it. Fix it by hand (Ventoy does not accept comments or trailing commas), then reload.",
        pt:
            "O BootStick não vai mexer nele. Corrija à mão (o Ventoy não aceita comentários nem vírgula sobrando) e recarregue.",
        es:
            "BootStick no lo tocará. Corrígelo a mano (Ventoy no admite comentarios ni comas sobrantes) y vuelve a cargar."
    )
    let configReload = LText(en: "Reload", pt: "Recarregar", es: "Recargar")
    let configSaved = LText(
        en: "Saved. The previous file was kept as %@.", pt: "Salvo. O arquivo anterior ficou como %@.",
        es: "Guardado. El archivo anterior quedó como %@.")
    let configSavedFirst = LText(en: "Saved.", pt: "Salvo.", es: "Guardado.")
    let configUnsaved = LText(en: "Unsaved changes", pt: "Alterações não salvas", es: "Cambios sin guardar")
    let configSave = LText(en: "Save", pt: "Salvar", es: "Guardar")
    let configRevert = LText(en: "Revert", pt: "Desfazer", es: "Deshacer")
    let configProblems = LText(en: "Fix before saving", pt: "Corrija antes de salvar", es: "Corrige antes de guardar")
    let configWarnings = LText(en: "Heads up", pt: "Atenção", es: "Atención")

    // MARK: - Sections and buttons

    let sectionMenu = LText(en: "Menu", pt: "Menu", es: "Menú")
    let sectionFiles = LText(en: "Files shown", pt: "Arquivos exibidos", es: "Archivos mostrados")
    let sectionWindows = LText(
        en: "Windows and keyboard", pt: "Windows e teclado", es: "Windows y teclado")
    let sectionTheme = LText(en: "Theme", pt: "Tema", es: "Tema")
    let sectionAliases = LText(en: "Menu names", pt: "Nomes no menu", es: "Nombres en el menú")
    let sectionAutoInstall = LText(
        en: "Automatic install", pt: "Instalação automática", es: "Instalación automática")
    let sectionPersistence = LText(en: "Persistence", pt: "Persistência", es: "Persistencia")

    let buttonAdd = LText(en: "Add", pt: "Adicionar", es: "Añadir")
    let buttonRemove = LText(en: "Remove", pt: "Remover", es: "Quitar")
    let buttonUseDefault = LText(en: "Use default", pt: "Usar o padrão", es: "Usar el predeterminado")
    let buttonPick = LText(en: "Pick from the stick", pt: "Escolher no pendrive", es: "Elegir en la unidad")
    let pickNothing = LText(
        en: "Nothing suitable found on the stick", pt: "Nada adequado encontrado no pendrive",
        es: "No se encontró nada adecuado en la unidad")
    let addPath = LText(en: "Add a path", pt: "Adicionar um caminho", es: "Añadir una ruta")

    // MARK: - Control options

    let controlDefault = LText(en: "Default: %@", pt: "Padrão: %@", es: "Predeterminado: %@")
    let controlNoDefault = LText(
        en: "Not set: Ventoy decides", pt: "Não definido: o Ventoy decide", es: "Sin definir: Ventoy decide")
    let controlMaxLevelMax = LText(en: "max", pt: "máximo", es: "máximo")
    let resLock0 = LText(en: "Do not lock", pt: "Não travar", es: "No bloquear")
    let resLock1 = LText(en: "Highest resolution", pt: "Maior resolução", es: "Máxima resolución")
    let resLock2 = LText(en: "Fixed 1024×768", pt: "Fixa em 1024×768", es: "Fija en 1024×768")
    let resLock3 = LText(
        en: "At least 1024×768", pt: "No mínimo 1024×768", es: "Al menos 1024×768")
    let dotUnderscoreWarning = LText(
        en:
            "macOS can leave hidden “._” copies next to your files. Turn this on so Ventoy does not list them as images.",
        pt:
            "O macOS pode deixar cópias ocultas “._” ao lado dos seus arquivos. Ative para o Ventoy não listá-las como imagens.",
        es:
            "macOS puede dejar copias ocultas “._” junto a tus archivos. Actívalo para que Ventoy no las muestre como imágenes."
    )

    let controlTitles: [ControlKey: LText] = [
        .menuLanguage: LText(
            en: "Menu language code", pt: "Código do idioma do menu", es: "Código de idioma del menú"),
        .defaultMenuMode: LText(en: "Tree view menu", pt: "Menu em árvore", es: "Menú en árbol"),
        .treeViewMenuStyle: LText(
            en: "Hide folder and size prefixes in tree view",
            pt: "Ocultar prefixos de pasta e tamanho na árvore",
            es: "Ocultar prefijos de carpeta y tamaño en el árbol"),
        .filtDotUnderscoreFile: LText(
            en: "Hide files that start with “._”", pt: "Ocultar arquivos que começam com “._”",
            es: "Ocultar archivos que empiezan por “._”"),
        .sortCaseSensitive: LText(
            en: "Case-sensitive sorting", pt: "Ordenar diferenciando maiúsculas", es: "Ordenar distinguiendo mayúsculas"
        ),
        .maxSearchLevel: LText(
            en: "Folder levels to search", pt: "Níveis de pasta a procurar", es: "Niveles de carpeta a buscar"),
        .defaultSearchRoot: LText(
            en: "Only search in this folder", pt: "Procurar só nesta pasta", es: "Buscar solo en esta carpeta"),
        .menuTimeout: LText(
            en: "Menu timeout (seconds)", pt: "Tempo do menu (segundos)", es: "Tiempo del menú (segundos)"),
        .defaultImage: LText(
            en: "Image to boot by default", pt: "Imagem para iniciar por padrão", es: "Imagen para arrancar por defecto"
        ),
        .vhdNoWarning: LText(
            en: "Hide the VHD warning when the stick is not NTFS",
            pt: "Ocultar o aviso de VHD quando o pendrive não é NTFS",
            es: "Ocultar el aviso de VHD cuando la unidad no es NTFS"),
        .defaultKbdLayout: LText(en: "Keyboard layout", pt: "Layout do teclado", es: "Distribución del teclado"),
        .fileFilterISO: LText(en: "Hide .iso files", pt: "Ocultar arquivos .iso", es: "Ocultar archivos .iso"),
        .fileFilterWIM: LText(en: "Hide .wim files", pt: "Ocultar arquivos .wim", es: "Ocultar archivos .wim"),
        .fileFilterEFI: LText(en: "Hide .efi files", pt: "Ocultar arquivos .efi", es: "Ocultar archivos .efi"),
        .fileFilterIMG: LText(en: "Hide .img files", pt: "Ocultar arquivos .img", es: "Ocultar archivos .img"),
        .fileFilterVHD: LText(
            en: "Hide .vhd and .vhdx files", pt: "Ocultar arquivos .vhd e .vhdx", es: "Ocultar archivos .vhd y .vhdx"),
        .fileFilterVTOY: LText(en: "Hide .vtoy files", pt: "Ocultar arquivos .vtoy", es: "Ocultar archivos .vtoy"),
        .win11BypassCheck: LText(
            en: "Windows 11: skip the hardware checks", pt: "Windows 11: ignorar as verificações de hardware",
            es: "Windows 11: omitir las comprobaciones de hardware"),
        .win11BypassNRO: LText(
            en: "Windows 11: allow a local account (BypassNRO)",
            pt: "Windows 11: permitir conta local (BypassNRO)",
            es: "Windows 11: permitir una cuenta local (BypassNRO)"),
        .secondaryBootMenu: LText(
            en: "Show the second boot menu", pt: "Mostrar o segundo menu de boot",
            es: "Mostrar el segundo menú de arranque"),
        .secondaryTimeout: LText(
            en: "Second menu timeout (seconds)", pt: "Tempo do segundo menu (segundos)",
            es: "Tiempo del segundo menú (segundos)"),
        .showPasswordAsterisk: LText(
            en: "Show asterisks when typing a password", pt: "Mostrar asteriscos ao digitar a senha",
            es: "Mostrar asteriscos al escribir la contraseña"),
        .winUEFIResLock: LText(
            en: "Windows UEFI screen resolution", pt: "Resolução de tela do Windows em UEFI",
            es: "Resolución de pantalla de Windows en UEFI"),
        .secureBootPolicy: LText(
            en: "Follow the Secure Boot policy", pt: "Seguir a política do Secure Boot",
            es: "Seguir la política de Secure Boot"),
    ]

    let controlHints: [ControlKey: LText] = [
        .menuLanguage: LText(
            en: "Examples from Ventoy’s docs: en_US, zh_CN, de_DE. Any other code is saved as typed.",
            pt: "Exemplos da documentação do Ventoy: en_US, zh_CN, de_DE. Outro código é salvo como digitado.",
            es: "Ejemplos de la documentación de Ventoy: en_US, zh_CN, de_DE. Otro código se guarda tal cual."),
        .maxSearchLevel: LText(
            en: "“max”, or a number of folder levels (0 = only the root).",
            pt: "“max” ou um número de níveis de pasta (0 = só a raiz).",
            es: "“max” o un número de niveles de carpeta (0 = solo la raíz)."),
        .defaultSearchRoot: LText(
            en: "A path from the root of the stick, like /ISO.",
            pt: "Um caminho a partir da raiz do pendrive, como /ISO.",
            es: "Una ruta desde la raíz de la unidad, como /ISO."),
        .defaultImage: LText(
            en: "Must be inside the search folder when one is set.",
            pt: "Precisa estar dentro da pasta de busca, quando há uma.",
            es: "Debe estar dentro de la carpeta de búsqueda, si hay una."),
        .secondaryTimeout: LText(
            en: "Only used while the second boot menu is on.",
            pt: "Só vale com o segundo menu de boot ligado.",
            es: "Solo se usa con el segundo menú de arranque activado."),
    ]

    // MARK: - Theme

    let themeUse = LText(en: "Use a custom theme", pt: "Usar um tema personalizado", es: "Usar un tema personalizado")
    let themeFiles = LText(
        en: "Theme file (theme.txt)", pt: "Arquivo do tema (theme.txt)", es: "Archivo del tema (theme.txt)")
    let themeFonts = LText(en: "Font files (.pf2)", pt: "Arquivos de fonte (.pf2)", es: "Archivos de fuente (.pf2)")
    let themeDisplayMode = LText(en: "Display mode", pt: "Modo de exibição", es: "Modo de pantalla")
    let themeGfxmode = LText(
        en: "Resolution (gfxmode, or max)", pt: "Resolução (gfxmode, ou max)", es: "Resolución (gfxmode, o max)")
    let themeLeft = LText(
        en: "Version label, from the left", pt: "Rótulo de versão, a partir da esquerda",
        es: "Etiqueta de versión, desde la izquierda")
    let themeTop = LText(
        en: "Version label, from the top", pt: "Rótulo de versão, a partir do topo",
        es: "Etiqueta de versión, desde arriba")
    let themeColor = LText(
        en: "Version label color", pt: "Cor do rótulo de versão", es: "Color de la etiqueta de versión")
    let themeSerial = LText(en: "Serial parameters", pt: "Parâmetros da serial", es: "Parámetros del puerto serie")
    let themeDefaultFile = LText(
        en: "Default theme (1 = first, 0 = random)", pt: "Tema padrão (1 = primeiro, 0 = aleatório)",
        es: "Tema predeterminado (1 = primero, 0 = al azar)")
    let themeResolutionFit = LText(
        en: "Only themes that match the screen resolution", pt: "Só temas que combinam com a resolução da tela",
        es: "Solo temas que coinciden con la resolución de pantalla")
    let themeNotesFonts = LText(
        en: "Paths start with “/” and point to files on the stick.",
        pt: "Os caminhos começam com “/” e apontam para arquivos do pendrive.",
        es: "Las rutas empiezan por “/” y apuntan a archivos de la unidad.")

    // MARK: - Names, automatic install, persistence

    let aliasEmpty = LText(
        en: "No custom names yet. Add one to show a friendlier name in the boot menu.",
        pt: "Ainda sem nomes personalizados. Adicione um para mostrar um nome mais amigável no menu de boot.",
        es: "Aún no hay nombres personalizados. Añade uno para mostrar un nombre más claro en el menú de arranque.")
    let kindFile = LText(en: "File", pt: "Arquivo", es: "Archivo")
    let kindFolder = LText(en: "Folder", pt: "Pasta", es: "Carpeta")
    let kindParentFolder = LText(
        en: "Folder (all its images)", pt: "Pasta (todas as imagens dela)", es: "Carpeta (todas sus imágenes)")
    let fieldPath = LText(en: "Path", pt: "Caminho", es: "Ruta")
    let fieldAlias = LText(en: "Name shown", pt: "Nome exibido", es: "Nombre mostrado")
    let autoInstallEmpty = LText(
        en: "No automatic installs yet. A template (kickstart, unattend.xml…) answers the installer’s questions.",
        pt:
            "Ainda sem instalações automáticas. Um modelo (kickstart, unattend.xml…) responde às perguntas do instalador.",
        es:
            "Aún no hay instalaciones automáticas. Una plantilla (kickstart, unattend.xml…) responde a las preguntas del instalador."
    )
    let fieldTemplates = LText(en: "Template files", pt: "Arquivos de modelo", es: "Archivos de plantilla")
    let persistenceEmpty = LText(
        en: "No persistence yet. It keeps changes between boots of a Linux live image.",
        pt: "Ainda sem persistência. Ela guarda as alterações entre boots de uma imagem Linux live.",
        es: "Aún no hay persistencia. Guarda los cambios entre arranques de una imagen Linux live.")
    let persistenceNote = LText(
        en:
            "The .dat file is an ext4 image that macOS cannot create. Make it on Linux (CreatePersistentImg.sh) and copy it to the stick.",
        pt:
            "O arquivo .dat é uma imagem ext4 que o macOS não consegue criar. Crie no Linux (CreatePersistentImg.sh) e copie para o pendrive.",
        es:
            "El archivo .dat es una imagen ext4 que macOS no puede crear. Créalo en Linux (CreatePersistentImg.sh) y cópialo a la unidad."
    )
    let fieldImage = LText(en: "Image", pt: "Imagem", es: "Imagen")
    let fieldBackends = LText(
        en: "Persistence files (.dat)", pt: "Arquivos de persistência (.dat)", es: "Archivos de persistencia (.dat)")
    let fieldAutosel = LText(
        en: "Pick automatically (0 = none, 1 = first…)", pt: "Escolher automaticamente (0 = nenhum, 1 = primeiro…)",
        es: "Elegir automáticamente (0 = ninguno, 1 = primero…)")
    let fieldTimeout = LText(
        en: "Menu timeout (seconds)", pt: "Tempo do menu (segundos)", es: "Tiempo del menú (segundos)")
    let fieldSet = LText(en: "Set", pt: "Definir", es: "Definir")

    // MARK: - Problems

    let issuePathNotAbsolute = LText(
        en: "%@: “%@” must start with “/”, a path from the root of the stick.",
        pt: "%@: “%@” precisa começar com “/”, um caminho a partir da raiz do pendrive.",
        es: "%@: “%@” debe empezar por “/”, una ruta desde la raíz de la unidad.")
    let issuePathTrailingSlash = LText(
        en: "%@: “%@” must not end with “/”.", pt: "%@: “%@” não pode terminar com “/”.",
        es: "%@: “%@” no puede terminar en “/”.")
    let issueNotNegative = LText(
        en: "%@: %@ must be 0 or more.", pt: "%@: %@ precisa ser 0 ou mais.", es: "%@: %@ debe ser 0 o más.")
    let issueNotZeroOrOne = LText(
        en: "%@: %@ must be 0 or 1.", pt: "%@: %@ precisa ser 0 ou 1.", es: "%@: %@ debe ser 0 o 1.")
    let issueControlValue = LText(
        en: "%@: “%@” is not a value Ventoy accepts.", pt: "%@: “%@” não é um valor aceito pelo Ventoy.",
        es: "%@: “%@” no es un valor que Ventoy acepte.")
    let issueDisplayMode = LText(
        en: "theme.display_mode: “%@” must be GUI, CLI, serial or serial_console.",
        pt: "theme.display_mode: “%@” precisa ser GUI, CLI, serial ou serial_console.",
        es: "theme.display_mode: “%@” debe ser GUI, CLI, serial o serial_console.")
    let issueAliasEmpty = LText(
        en: "%@: the name shown cannot be empty.", pt: "%@: o nome exibido não pode ficar vazio.",
        es: "%@: el nombre mostrado no puede estar vacío.")
    let issueBothTargets = LText(
        en: "%@: use either a file or a folder, not both.", pt: "%@: use arquivo ou pasta, não os dois.",
        es: "%@: usa un archivo o una carpeta, no ambos.")
    let issueTemplateMissing = LText(
        en: "%@: pick at least one template file.", pt: "%@: escolha pelo menos um arquivo de modelo.",
        es: "%@: elige al menos un archivo de plantilla.")
    let issueBackendMissing = LText(
        en: "%@: pick at least one persistence file.", pt: "%@: escolha pelo menos um arquivo de persistência.",
        es: "%@: elige al menos un archivo de persistencia.")
    let issueImageOutsideRoot = LText(
        en: "The default image “%@” is outside the search folder “%@”, so Ventoy will ignore it.",
        pt: "A imagem padrão “%@” está fora da pasta de busca “%@”, então o Ventoy vai ignorá-la.",
        es: "La imagen predeterminada “%@” está fuera de la carpeta de búsqueda “%@”, así que Ventoy la ignorará.")
    let issueSecondaryTimeout = LText(
        en: "The second menu timeout only works while the second boot menu is on.",
        pt: "O tempo do segundo menu só vale com o segundo menu de boot ligado.",
        es: "El tiempo del segundo menú solo funciona con el segundo menú de arranque activado.")
    let issueAutoselRange = LText(
        en: "%@: automatic pick %@ is beyond the %@ file(s) listed.",
        pt: "%@: a escolha automática %@ passa dos %@ arquivo(s) listados.",
        es: "%@: la elección automática %@ supera los %@ archivo(s) listados.")
    let issueThemeDefaultFile = LText(
        en: "The default theme only applies when there is a list of theme files.",
        pt: "O tema padrão só vale quando há uma lista de arquivos de tema.",
        es: "El tema predeterminado solo vale cuando hay una lista de archivos de tema.")
    let issueResolutionFit = LText(
        en: "Matching by resolution needs two or more theme files and a default theme of 0.",
        pt: "Combinar pela resolução exige dois ou mais temas e o tema padrão em 0.",
        es: "Coincidir por resolución requiere dos o más temas y el tema predeterminado en 0.")
    let issueSerialParam = LText(
        en: "Serial parameters are only used in the serial display modes.",
        pt: "Os parâmetros da serial só valem nos modos de exibição serial.",
        es: "Los parámetros del puerto serie solo se usan en los modos de pantalla serie.")
    let issueDuplicate = LText(
        en: "%@: “%@” is already named above; Ventoy will use only one of them.",
        pt: "%@: “%@” já recebeu um nome acima; o Ventoy usará só um deles.",
        es: "%@: “%@” ya tiene un nombre arriba; Ventoy usará solo uno.")

    // MARK: - Errors

    let errorInvalidJSON = LText(
        en: "The file is not valid JSON: %@", pt: "O arquivo não é um JSON válido: %@",
        es: "El archivo no es un JSON válido: %@")
    let errorTrailingComma = LText(
        en: "There is a comma before a closing bracket at line %@. Ventoy’s parser may not accept it.",
        pt: "Há uma vírgula antes de um fechamento na linha %@. O parser do Ventoy pode não aceitá-la.",
        es: "Hay una coma antes de un cierre en la línea %@. El analizador de Ventoy puede no aceptarla.")
    let errorNotAnObject = LText(
        en: "The file must hold one JSON object, { … }.", pt: "O arquivo precisa conter um objeto JSON, { … }.",
        es: "El archivo debe contener un objeto JSON, { … }.")
    let errorWrongType = LText(
        en: "“%@” should be %@.", pt: "“%@” deveria ser %@.", es: "“%@” debería ser %@.")
    let errorIO = LText(
        en: "Could not read or write the file: %@", pt: "Não consegui ler ou gravar o arquivo: %@",
        es: "No se pudo leer o escribir el archivo: %@")

    // MARK: - Lookups

    func title(for key: ControlKey) -> String {
        (controlTitles[key] ?? LText(en: key.rawValue, pt: key.rawValue, es: key.rawValue)).string
    }

    func hint(for key: ControlKey) -> String? { controlHints[key]?.string }

    func resolutionLockLabel(_ value: String) -> String {
        switch value {
        case "0": return resLock0.string
        case "1": return resLock1.string
        case "2": return resLock2.string
        default: return resLock3.string
        }
    }
}

extension ConfigStrings {
    /// Every text, by name (for the tests that check translations): the stored ones and the per-option titles and hints.
    var all: [(name: String, text: LText)] {
        var result: [(name: String, text: LText)] = Mirror(reflecting: self).children.compactMap { child in
            guard let name = child.label, let text = child.value as? LText else { return nil }
            return (name, text)
        }
        for key in ControlKey.allCases {
            if let t = controlTitles[key] { result.append(("controlTitle.\(key.rawValue)", t)) }
            if let h = controlHints[key] { result.append(("controlHint.\(key.rawValue)", h)) }
        }
        return result
    }
}
