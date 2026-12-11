import Foundation

// Every text the person can read lives in this file, in English, Portuguese and Spanish side by side.
// `LText` has three required fields, so a text with a language missing does not compile; a test also checks that
// no language is empty and that the `%@` arguments agree across the three.
//
// Use `L.something.string` for a plain text and `L.something.format(a, b)` for one with `%@` placeholders. Arguments
// are always passed as Strings (so the only placeholder is `%@`, optionally positional: `%2$@`).
// Code, comments and docs are in English.
//
// To add a language: a case in `Lang`, a field in `LText`, and a translation in every text below.

enum Lang: String, CaseIterable {
    case en, pt, es

    /// The language of this run: `BOOTSTICK_LANG` (en|pt|es) if set, else the system's, resolved once.
    static let current = resolve(
        preferred: Locale.preferredLanguages,
        override: ProcessInfo.processInfo.environment["BOOTSTICK_LANG"]
    )

    /// The first of the person's preferred languages that is one of ours; English when none is.
    static func resolve(preferred: [String], override: String?) -> Lang {
        if let o = override?.trimmingCharacters(in: .whitespaces).lowercased(), let forced = Lang(rawValue: o) {
            return forced
        }
        for identifier in preferred {
            let code = identifier.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init)
            if let code, let lang = Lang(rawValue: code) { return lang }
        }
        return .en
    }
}

struct LText {
    let en: String
    let pt: String
    let es: String

    func resolve(_ lang: Lang) -> String {
        switch lang {
        case .en: return en
        case .pt: return pt
        case .es: return es
        }
    }

    var string: String { resolve(Lang.current) }

    /// Fills the `%@` placeholders in order (or by position, `%1$@`).
    func format(_ args: String...) -> String {
        String(format: string, arguments: args)
    }

    func format(_ lang: Lang, _ args: [String]) -> String {
        String(format: resolve(lang), arguments: args)
    }
}

// `L` reads like a namespace at every call site (L.installDone.string), so it keeps its capital.
// swift-format-ignore: AlwaysUseLowerCamelCase
let L = Strings()

struct Strings {
    // MARK: - Brand

    let appName = LText(en: "BootStick", pt: "BootStick", es: "BootStick")
    let defaultLabel = LText(en: "Ventoy", pt: "Ventoy", es: "Ventoy")

    // MARK: - Disk layout

    let layoutTooSmall = LText(
        en: "Drive too small. Minimum: %@.",
        pt: "Pendrive pequeno demais. Mínimo: %@.",
        es: "Unidad demasiado pequeña. Mínimo: %@.")
    let layoutTooLargeForMBR = LText(
        en: "Disks above 2 TiB do not fit an MBR partition table (GPT is not supported yet).",
        pt: "Discos acima de 2 TiB não cabem em tabela MBR (GPT ainda não é suportado).",
        es: "Los discos de más de 2 TiB no caben en una tabla MBR (GPT aún no es compatible).")
    let layoutReserveTooLarge = LText(
        en: "The reserved space leaves too little room for ISOs.",
        pt: "O espaço reservado não deixa área suficiente para as ISOs.",
        es: "El espacio reservado no deja suficiente área para las ISO.")

    // MARK: - MBR

    let mbrBadTemplate = LText(
        en: "Invalid Ventoy boot.img: %@.",
        pt: "boot.img do Ventoy inválido: %@.",
        es: "boot.img de Ventoy no válido: %@.")
    let mbrTemplateSize = LText(
        en: "size %@, expected 512",
        pt: "tamanho %@, esperado 512",
        es: "tamaño %@, se esperaba 512")
    let mbrTemplateNoSignature = LText(
        en: "no 55 AA signature",
        pt: "sem assinatura 55 AA",
        es: "sin firma 55 AA")
    let mbrBadSector = LText(
        en: "Sector 0 has no MBR signature (55 AA).",
        pt: "Setor 0 não tem assinatura MBR (55 AA).",
        es: "El sector 0 no tiene firma MBR (55 AA).")

    // MARK: - xz

    let xzInitFailed = LText(
        en: "Could not start the xz decompressor.",
        pt: "Não consegui iniciar o descompressor xz.",
        es: "No pude iniciar el descompresor xz.")
    let xzCorrupt = LText(
        en: "The .xz file is corrupt or incomplete.",
        pt: "Arquivo .xz corrompido ou incompleto.",
        es: "El archivo .xz está dañado o incompleto.")
    let xzEmpty = LText(
        en: "The .xz file decompressed to zero bytes.",
        pt: "Arquivo .xz descomprimiu para zero bytes.",
        es: "El archivo .xz se descomprimió a cero bytes.")

    // MARK: - Ventoy package files

    let assetsMissing = LText(
        en: "Ventoy package file missing: %@.",
        pt: "Arquivo do pacote Ventoy ausente: %@.",
        es: "Falta un archivo del paquete de Ventoy: %@.")
    let assetsInvalid = LText(
        en: "Invalid Ventoy package: %@.",
        pt: "Pacote Ventoy inválido: %@.",
        es: "Paquete de Ventoy no válido: %@.")
    let assetsEmptyVersion = LText(
        en: "empty version file",
        pt: "version vazio",
        es: "archivo version vacío")
    let assetsCoreTooBig = LText(
        en: "core.img has %@ bytes and does not fit sectors 1…2047",
        pt: "core.img com %@ bytes não cabe nos setores 1…2047",
        es: "core.img de %@ bytes no cabe en los sectores 1…2047")
    let assetsEFIWrongSize = LText(
        en: "ventoy.disk.img has %@ bytes, expected %@",
        pt: "ventoy.disk.img com %@ bytes, esperado %@",
        es: "ventoy.disk.img tiene %@ bytes, se esperaban %@")
    let assetsEFINoLabel = LText(
        en: "ventoy.disk.img without the VTOYEFI label",
        pt: "ventoy.disk.img sem o rótulo VTOYEFI",
        es: "ventoy.disk.img sin la etiqueta VTOYEFI")

    // MARK: - Download and extraction

    let packageNetwork = LText(
        en: "Network failure while fetching Ventoy: %@",
        pt: "Falha de rede ao buscar o Ventoy: %@",
        es: "Fallo de red al obtener Ventoy: %@")
    let packageUnexpectedResponse = LText(
        en: "unexpected API response",
        pt: "resposta da API inesperada",
        es: "respuesta inesperada de la API")
    let packageNoAsset = LText(
        en: "The Ventoy release has no linux.tar.gz package.",
        pt: "A release do Ventoy não tem o pacote linux.tar.gz.",
        es: "La versión de Ventoy no incluye el paquete linux.tar.gz.")
    let packageNoChecksum = LText(
        en: "I could not find the official SHA-256 of the package, and I refuse to continue without it.",
        pt: "Não achei o SHA-256 oficial do pacote; recusei continuar sem ele.",
        es: "No encontré el SHA-256 oficial del paquete y me niego a continuar sin él.")
    let packageChecksumMismatch = LText(
        en: "The package SHA-256 does not match (expected %@…, got %@…).",
        pt: "SHA-256 do pacote não confere (esperado %@…, obtido %@…).",
        es: "El SHA-256 del paquete no coincide (esperado %@…, obtenido %@…).")
    let packageExtractFailed = LText(
        en: "Failed to extract the package: %@",
        pt: "Falha ao extrair o pacote: %@",
        es: "Error al extraer el paquete: %@")
    let packageUnrecognizedName = LText(
        en: "Unrecognized package name: %@ (expected ventoy-X.Y.Z-linux.tar.gz).",
        pt: "Nome de pacote não reconhecido: %@ (esperado ventoy-X.Y.Z-linux.tar.gz).",
        es: "Nombre de paquete no reconocido: %@ (se esperaba ventoy-X.Y.Z-linux.tar.gz).")
    let packageOfflineNoCopy = LText(
        en: "no internet and no local copy; run “bootstick fetch” while online or use --package",
        pt: "sem internet e sem cópia local; rode “bootstick fetch” com conexão ou use --package",
        es: "sin internet y sin copia local; ejecuta “bootstick fetch” con conexión o usa --package")

    // MARK: - Raw device access

    let rawOpenFailed = LText(
        en: "Could not open %@: %@%@",
        pt: "Não consegui abrir %@: %@%@",
        es: "No pude abrir %@: %@%@")
    let rawNeedsAdmin = LText(
        en: " (administrator permission required)",
        pt: " (precisa de root / permissão de administrador)",
        es: " (requiere permisos de administrador)")
    let rawShortRead = LText(
        en: "Incomplete read at offset %@.",
        pt: "Leitura incompleta no deslocamento %@.",
        es: "Lectura incompleta en el desplazamiento %@.")

    // MARK: - Disks and safety

    let diskInvalidID = LText(
        en: "Invalid disk identifier: “%@” (use something like disk4, the whole disk).",
        pt: "Identificador de disco inválido: “%@” (use algo como disk4, o disco inteiro).",
        es: "Identificador de disco no válido: “%@” (usa algo como disk4, el disco completo).")
    let diskutilFailed = LText(
        en: "diskutil failed: %@",
        pt: "diskutil falhou: %@",
        es: "diskutil falló: %@")
    let diskutilUnexpectedPlist = LText(
        en: "unexpected plist",
        pt: "plist inesperado",
        es: "plist inesperado")
    let diskUnsafe = LText(
        en: "Disk refused for safety: %@",
        pt: "Disco recusado por segurança: %@",
        es: "Disco rechazado por seguridad: %@")
    let diskSizeMismatch = LText(
        en: "The disk changed: confirmed %@ bytes, now %@. Nothing was written.",
        pt: "O disco mudou: confirmação era %@ bytes, agora são %@. Nada foi gravado.",
        es: "El disco cambió: la confirmación era de %@ bytes, ahora son %@. No se escribió nada.")
    let diskConfirmationRequired = LText(
        en: "Size confirmation missing (--confirm-size).",
        pt: "Falta a confirmação de tamanho (--confirm-size).",
        es: "Falta la confirmación de tamaño (--confirm-size).")
    let unsafeNotWhole = LText(
        en: "%@ is not a whole disk",
        pt: "%@ não é um disco inteiro",
        es: "%@ no es un disco completo")
    let unsafeInternal = LText(
        en: "%@ is an internal disk",
        pt: "%@ é um disco interno",
        es: "%@ es un disco interno")
    let unsafeSystemImage = LText(
        en: "%@ is a system image",
        pt: "%@ é imagem do sistema",
        es: "%@ es una imagen del sistema")
    let unsafeNotExternal = LText(
        en: "%@ is neither external nor removable",
        pt: "%@ não é externo nem removível",
        es: "%@ no es externo ni extraíble")
    let unsafeVirtual = LText(
        en: "%@ is a virtual disk",
        pt: "%@ é um disco virtual",
        es: "%@ es un disco virtual")
    let unsafeSystemVolume = LText(
        en: "%@ contains the system volume",
        pt: "%@ contém o volume do sistema",
        es: "%@ contiene el volumen del sistema")
    let unsafeBlockSize = LText(
        en: "sector size is %@ bytes (4Kn disks are not supported yet)",
        pt: "setor de %@ bytes (discos 4Kn ainda não são suportados)",
        es: "sectores de %@ bytes (los discos 4Kn aún no son compatibles)")
    let unsafeUnknownSize = LText(
        en: "disk size unknown",
        pt: "tamanho do disco desconhecido",
        es: "tamaño del disco desconocido")

    // MARK: - Installer errors

    let installBadLabel = LText(
        en: "Invalid volume name: “%@” (1 to 11 characters, none of / : \\ \" ' * ? < > |).",
        pt: "Nome de volume inválido: “%@” (1 a 11 caracteres, sem / : \\ \" ' * ? < > |).",
        es: "Nombre de volumen no válido: “%@” (de 1 a 11 caracteres, sin / : \\ \" ' * ? < > |).")
    let labelRules = LText(
        en: "1–11 characters, none of / : \\ \" ' * ? < > |",
        pt: "1–11 caracteres, sem / : \\ \" ' * ? < > |",
        es: "1–11 caracteres, sin / : \\ \" ' * ? < > |")
    let installImage = LText(
        en: "Disk image: %@",
        pt: "Imagem de disco: %@",
        es: "Imagen de disco: %@")
    let installFormatFailed = LText(
        en: "Failed to format the data partition: %@",
        pt: "Falha ao formatar a partição de dados: %@",
        es: "Error al formatear la partición de datos: %@")
    let installVerifyFailed = LText(
        en: "Verification failed: %@",
        pt: "Verificação falhou: %@",
        es: "La verificación falló: %@")
    let installNotVentoy = LText(
        en: "This disk does not look like a Ventoy drive (%@). Use Install instead of Update.",
        pt: "Este disco não parece um pendrive Ventoy (%@). Use Instalar em vez de Atualizar.",
        es: "Este disco no parece una unidad Ventoy (%@). Usa Instalar en lugar de Actualizar.")
    let notVentoyNoMBR = LText(
        en: "no MBR table",
        pt: "sem tabela MBR",
        es: "sin tabla MBR")
    let notVentoyDataPartition = LText(
        en: "data partition does not match the Ventoy layout",
        pt: "partição de dados fora do padrão",
        es: "la partición de datos no sigue el diseño de Ventoy")
    let notVentoyNoEFI = LText(
        en: "32 MB EFI partition not found",
        pt: "partição EFI de 32 MB não encontrada",
        es: "no se encontró la partición EFI de 32 MB")
    let notVentoyNoLabel = LText(
        en: "EFI partition without the VTOYEFI label",
        pt: "partição EFI sem rótulo VTOYEFI",
        es: "partición EFI sin la etiqueta VTOYEFI")
    let imageMissing = LText(
        en: "file %@ does not exist or is empty",
        pt: "arquivo %@ não existe ou está vazio",
        es: "el archivo %@ no existe o está vacío")
    let imageBadSize = LText(
        en: "the size must be a multiple of 512 bytes",
        pt: "tamanho precisa ser múltiplo de 512 bytes",
        es: "el tamaño debe ser múltiplo de 512 bytes")
    let imageAttachFailed = LText(
        en: "hdiutil attach failed: %@",
        pt: "hdiutil attach falhou: %@",
        es: "hdiutil attach falló: %@")
    let imageNoDevice = LText(
        en: "could not find the device in the hdiutil output",
        pt: "não achei o dispositivo na saída do hdiutil",
        es: "no encontré el dispositivo en la salida de hdiutil")
    let formatPartitionMissing = LText(
        en: "partition %@ did not show up with the expected size; unplug and replug the drive and try again",
        pt: "a partição %@ não apareceu com o tamanho esperado; desconecte e reconecte o pendrive e tente de novo",
        es:
            "la partición %@ no apareció con el tamaño esperado; desconecta y vuelve a conectar la unidad e inténtalo de nuevo"
    )

    // MARK: - Progress messages

    let progressCheckingDisk = LText(
        en: "Checking the disk…", pt: "Verificando o disco…", es: "Comprobando el disco…")
    let progressCheckingDrive = LText(
        en: "Checking the drive…", pt: "Verificando o pendrive…", es: "Comprobando la unidad…")
    let progressUnmounting = LText(
        en: "Unmounting volumes…", pt: "Desmontando volumes…", es: "Desmontando volúmenes…")
    let progressWritingBoot = LText(
        en: "Writing MBR and GRUB…", pt: "Gravando MBR e GRUB…", es: "Escribiendo MBR y GRUB…")
    let progressWritingEFI = LText(
        en: "Writing the EFI partition (32 MB)…",
        pt: "Gravando partição EFI (32 MB)…",
        es: "Escribiendo la partición EFI (32 MB)…")
    let progressFormatting = LText(
        en: "Formatting the data partition (exFAT)…",
        pt: "Formatando a partição de dados (exFAT)…",
        es: "Formateando la partición de datos (exFAT)…")
    let progressVerifyingWrite = LText(
        en: "Verifying what was written…",
        pt: "Conferindo o que foi gravado…",
        es: "Comprobando lo que se escribió…")
    let progressUpdatingGRUB = LText(
        en: "Updating GRUB…", pt: "Atualizando GRUB…", es: "Actualizando GRUB…")
    let progressUpdatingEFI = LText(
        en: "Updating the EFI partition…",
        pt: "Atualizando partição EFI…",
        es: "Actualizando la partición EFI…")
    let progressVerifying = LText(
        en: "Verifying…", pt: "Conferindo…", es: "Comprobando…")
    let progressDone = LText(
        en: "Done.", pt: "Pronto.", es: "Listo.")

    // MARK: - Verification checks (names and details)

    let checkMBRTable = LText(en: "MBR table", pt: "tabela MBR", es: "tabla MBR")
    let checkDataPartition = LText(en: "data partition", pt: "partição de dados", es: "partición de datos")
    let checkEFIPartition = LText(en: "EFI partition", pt: "partição EFI", es: "partición EFI")
    let checkEmptyEntries = LText(en: "empty entries", pt: "entradas vazias", es: "entradas vacías")
    let checkBootCode = LText(en: "boot code", pt: "código de boot", es: "código de arranque")
    let checkFullSector0 = LText(en: "full sector 0", pt: "setor 0 completo", es: "sector 0 completo")
    let checkCoreImage = LText(en: "GRUB core.img", pt: "GRUB core.img", es: "GRUB core.img")
    let checkEFIImage = LText(en: "EFI partition (32 MiB)", pt: "partição EFI (32 MiB)", es: "partición EFI (32 MiB)")
    let checkUpdate = LText(en: "update", pt: "atualização", es: "actualización")

    let detailNoSignature = LText(
        en: "sector 0 has no 55 AA signature",
        pt: "setor 0 sem assinatura 55 AA",
        es: "el sector 0 no tiene firma 55 AA")
    let detailDataOK = LText(
        en: "type 07, active, starts at 1 MiB",
        pt: "tipo 07, ativa, começa em 1 MiB",
        es: "tipo 07, activa, empieza en 1 MiB")
    let detailDataBad = LText(
        en: "expected type 07, active, at 1 MiB; found type %@ at %@",
        pt: "esperado tipo 07 ativa em 1 MiB; achei tipo %@ em %@",
        es: "se esperaba tipo 07 activa en 1 MiB; encontré tipo %@ en %@")
    let detailEFIOK = LText(
        en: "type EF, 32 MiB", pt: "tipo EF, 32 MiB", es: "tipo EF, 32 MiB")
    let detailEFIBad = LText(
        en: "expected type EF, 32 MiB, inside the disk",
        pt: "esperado tipo EF de 32 MiB dentro do disco",
        es: "se esperaba tipo EF de 32 MiB dentro del disco")
    let detailYes = LText(en: "yes", pt: "sim", es: "sí")
    let detailExtraPartitions = LText(
        en: "extra partitions in the table",
        pt: "partições extras na tabela",
        es: "particiones adicionales en la tabla")
    let detailBootOK = LText(
        en: "same as boot.img", pt: "igual ao boot.img", es: "igual a boot.img")
    let detailBootBad = LText(
        en: "differs from boot.img", pt: "difere do boot.img", es: "difiere de boot.img")
    let detailIdentical = LText(en: "identical", pt: "idêntico", es: "idéntico")
    let detailSector0Bad = LText(
        en: "differs from what was written", pt: "difere do gravado", es: "difiere de lo escrito")
    let detailCoreBad = LText(
        en: "differs from core.img", pt: "difere do core.img", es: "difiere de core.img")
    let detailEFIImageOK = LText(
        en: "identical to the package's (%@)",
        pt: "idêntica à do pacote %@",
        es: "idéntica a la del paquete %@")
    let detailEFIImageBad = LText(
        en: "first difference at byte %@",
        pt: "primeira diferença no byte %@",
        es: "primera diferencia en el byte %@")
    let detailUpdated = LText(en: "Ventoy %@", pt: "Ventoy %@", es: "Ventoy %@")

    // MARK: - Command line

    let cliUsage = LText(
        en: """
            BootStick %@ — creates Ventoy-format boot drives from macOS.

            USAGE
              bootstick list                                  list candidate external disks
              bootstick fetch                                 download and keep the latest Ventoy
              bootstick install <diskN|file.img> [options]    ERASES the disk and installs Ventoy
              bootstick update  <diskN|file.img> [options]    updates Ventoy without erasing the ISOs
              bootstick verify  <diskN|file.img> [options]    checks the drive (read-only)
              bootstick info    <diskN|file.img> [--json]     what the drive has: Ventoy version, style, Secure Boot
              bootstick copy <file…> --to <folder> [options]  copies ISOs to the drive, checking each with SHA-256
              bootstick theme <volume> [--refresh|--remove]   BootStick look for the boot menu on a mounted drive

            OPTIONS
              --label NAME          name of the data volume (default: Ventoy, up to 11 characters)
              --reserve MiB         free space reserved at the end of the disk (default: 0)
              --gpt                 GPT partition table instead of MBR (install; needed above 2 TiB)
              --no-secure-boot      Secure Boot support off (install; update changes it)
              --secure-boot         Secure Boot support on again (update; the default keeps the drive's setting)
              --force               update even when the drive already has this Ventoy version
              --package DIR|TARBALL use a prepared package (folder) or a local ventoy-X-linux.tar.gz
              --sha256 HASH         expected SHA-256 of the local tar.gz
              --confirm-size BYTES  confirm the disk size (without it, you are asked to type the disk name)
              --create-size MiB     create the empty .img file with this size before installing
              --progress-file FILE  write progress as JSON (one line per event)
              --to FOLDER           (copy) where the files go: the drive's volume or a folder in it
              --overwrite           (copy) replace files that have the same name
              --no-verify           (copy) do not read each copy back
              --json                (info) machine-readable output
              --no-theme            (install) keep Ventoy's own boot menu look instead of BootStick's
              --language en|pt|es   (install, theme) language of the boot menu footer (default: the system's)
              --refresh             (theme) only rewrite the one-line facts about each image
              --remove              (theme) take the BootStick look off again

            Writing to a real disk requires administrator rights: sudo bootstick install disk4

            BootStick is based on Ventoy (https://www.ventoy.net), which does the actual booting.
            """,
        pt: """
            BootStick %@ — cria pendrives no formato Ventoy a partir do macOS.

            USO
              bootstick list                                  discos externos candidatos
              bootstick fetch                                 baixa e guarda o Ventoy mais recente
              bootstick install <diskN|arquivo.img> [opções]  APAGA o disco e instala o Ventoy
              bootstick update  <diskN|arquivo.img> [opções]  atualiza o Ventoy sem apagar as ISOs
              bootstick verify  <diskN|arquivo.img> [opções]  confere (somente leitura)
              bootstick info    <diskN|arquivo.img> [--json]  o que o pendrive tem: versão do Ventoy, estilo, Secure Boot
              bootstick copy <arquivo…> --to <pasta> [opções] copia ISOs para o pendrive, conferindo cada uma com SHA-256
              bootstick theme <volume> [--refresh|--remove]   visual BootStick do menu de boot em um pendrive montado

            OPÇÕES
              --label NOME          nome do volume de dados (padrão: Ventoy, até 11 caracteres)
              --reserve MiB         espaço livre reservado no fim do disco (padrão: 0)
              --gpt                 tabela de partições GPT em vez de MBR (install; necessário acima de 2 TiB)
              --no-secure-boot      suporte a Secure Boot desligado (install; update altera)
              --secure-boot         suporte a Secure Boot ligado de novo (update; por padrão mantém o do pendrive)
              --force               atualiza mesmo que o pendrive já tenha esta versão do Ventoy
              --package DIR|TARBALL usa um pacote já preparado (pasta) ou um ventoy-X-linux.tar.gz local
              --sha256 HASH         SHA-256 esperado do tar.gz local
              --confirm-size BYTES  confirma o tamanho do disco (sem isso, pede para digitar o nome do disco)
              --create-size MiB     cria o arquivo .img vazio com esse tamanho antes de instalar
              --progress-file ARQ   grava o progresso em JSON (uma linha por evento)
              --to PASTA            (copy) para onde vão os arquivos: o volume do pendrive ou uma pasta nele
              --overwrite           (copy) substitui arquivos com o mesmo nome
              --no-verify           (copy) não relê cada cópia
              --json                (info) saída para máquina
              --no-theme            (install) mantém o visual original do menu do Ventoy em vez do BootStick
              --language en|pt|es   (install, theme) idioma do rodapé do menu de boot (padrão: o do sistema)
              --refresh             (theme) só reescreve a linha de informações de cada imagem
              --remove              (theme) tira o visual BootStick

            Gravar em disco real exige administrador: sudo bootstick install disk4

            O BootStick é baseado no Ventoy (https://www.ventoy.net), que faz a inicialização de fato.
            """,
        es: """
            BootStick %@ — crea unidades de arranque en formato Ventoy desde macOS.

            USO
              bootstick list                                  discos externos candidatos
              bootstick fetch                                 descarga y guarda el Ventoy más reciente
              bootstick install <diskN|archivo.img> [opciones]  BORRA el disco e instala Ventoy
              bootstick update  <diskN|archivo.img> [opciones]  actualiza Ventoy sin borrar las ISO
              bootstick verify  <diskN|archivo.img> [opciones]  comprueba la unidad (solo lectura)
              bootstick info    <diskN|archivo.img> [--json]  qué tiene la unidad: versión de Ventoy, estilo, Secure Boot
              bootstick copy <archivo…> --to <carpeta> [opciones]  copia ISO a la unidad, comprobando cada una con SHA-256
              bootstick theme <volumen> [--refresh|--remove]  aspecto BootStick del menú de arranque en una unidad montada

            OPCIONES
              --label NOMBRE        nombre del volumen de datos (por defecto: Ventoy, hasta 11 caracteres)
              --reserve MiB         espacio libre reservado al final del disco (por defecto: 0)
              --gpt                 tabla de particiones GPT en vez de MBR (install; necesario por encima de 2 TiB)
              --no-secure-boot      soporte de Secure Boot desactivado (install; update lo cambia)
              --secure-boot         soporte de Secure Boot activado otra vez (update; por defecto mantiene el de la unidad)
              --force               actualiza aunque la unidad ya tenga esta versión de Ventoy
              --package DIR|TARBALL usa un paquete ya preparado (carpeta) o un ventoy-X-linux.tar.gz local
              --sha256 HASH         SHA-256 esperado del tar.gz local
              --confirm-size BYTES  confirma el tamaño del disco (sin esto, se pide escribir el nombre del disco)
              --create-size MiB     crea el archivo .img vacío con ese tamaño antes de instalar
              --progress-file ARCH  escribe el progreso en JSON (una línea por evento)
              --to CARPETA          (copy) adónde van los archivos: el volumen de la unidad o una carpeta en él
              --overwrite           (copy) reemplaza archivos con el mismo nombre
              --no-verify           (copy) no relee cada copia
              --json                (info) salida para máquinas
              --no-theme            (install) mantiene el aspecto original del menú de Ventoy en vez del de BootStick
              --language en|pt|es   (install, theme) idioma del pie del menú de arranque (por defecto: el del sistema)
              --refresh             (theme) solo reescribe la línea de datos de cada imagen
              --remove              (theme) quita el aspecto BootStick

            Escribir en un disco real requiere administrador: sudo bootstick install disk4

            BootStick está basado en Ventoy (https://www.ventoy.net), que es quien arranca de verdad.
            """)
    let cliUnknownCommand = LText(
        en: "Unknown command: %@", pt: "Comando desconhecido: %@", es: "Comando desconocido: %@")
    let cliErrorPrefix = LText(en: "Error: %@", pt: "Erro: %@", es: "Error: %@")
    let cliNoExternalDisks = LText(
        en: "No external disk found.",
        pt: "Nenhum disco externo encontrado.",
        es: "No se encontró ningún disco externo.")
    let cliHasData = LText(en: "has data", pt: "com dados", es: "con datos")
    let cliEmpty = LText(en: "empty", pt: "vazio", es: "vacío")
    let cliFetching = LText(
        en: "Ventoy %@ — downloading and verifying SHA-256…",
        pt: "Ventoy %@ — baixando e conferindo SHA-256…",
        es: "Ventoy %@ — descargando y comprobando el SHA-256…")
    let cliFetched = LText(
        en: "Ventoy %@ ready at %@",
        pt: "Ventoy %@ pronto em %@",
        es: "Ventoy %@ listo en %@")
    let cliMissingTarget = LText(
        en: "Missing disk (e.g. disk4) or .img file.\n\n%@",
        pt: "Falta o disco (ex.: disk4) ou o arquivo .img.\n\n%@",
        es: "Falta el disco (p. ej. disk4) o el archivo .img.\n\n%@")
    let cliCreateSizeInvalid = LText(
        en: "--create-size needs a number of MiB (minimum 200).",
        pt: "--create-size precisa de um número de MiB (mínimo 200).",
        es: "--create-size necesita un número de MiB (mínimo 200).")
    let cliFileExists = LText(
        en: "%@ already exists; I will not overwrite it.",
        pt: "%@ já existe; não vou sobrescrever.",
        es: "%@ ya existe; no lo voy a sobrescribir.")
    let cliReserveInvalid = LText(
        en: "--reserve needs a number of MiB.",
        pt: "--reserve precisa de um número de MiB.",
        es: "--reserve necesita un número de MiB.")
    let cliInstalled = LText(
        en: "Ventoy %@ installed on %@. Data volume: %@ (%@)",
        pt: "Ventoy %@ instalado em %@. Volume de dados: %@ (%@)",
        es: "Ventoy %@ instalado en %@. Volumen de datos: %@ (%@)")
    let cliUpdated = LText(
        en: "Updated: %@. Your ISOs were preserved.",
        pt: "Atualizado: %@. As ISOs foram preservadas.",
        es: "Actualizado: %@. Tus ISO se conservaron.")
    let cliAllMatch = LText(
        en: "Everything matches Ventoy %@.",
        pt: "Tudo confere com o Ventoy %@.",
        es: "Todo coincide con Ventoy %@.")
    let cliDifferences = LText(
        en: "There are differences.", pt: "Há diferenças.", es: "Hay diferencias.")
    let cliRootRequired = LText(
        en: "Writing to a real disk requires administrator rights. Run: %@",
        pt: "Gravar em disco real exige administrador. Rode: %@",
        es: "Escribir en un disco real requiere administrador. Ejecuta: %@")
    let cliPackageMissing = LText(
        en: "--package: %@ does not exist.",
        pt: "--package: %@ não existe.",
        es: "--package: %@ no existe.")
    let cliConfirmSizeInvalid = LText(
        en: "--confirm-size must be the size in bytes.",
        pt: "--confirm-size precisa ser o tamanho em bytes.",
        es: "--confirm-size debe ser el tamaño en bytes.")
    let cliNoTerminal = LText(
        en: "No terminal to confirm with. Pass --confirm-size <bytes> (see “bootstick list”).",
        pt: "Sem terminal para confirmar. Passe --confirm-size <bytes> (veja “bootstick list”).",
        es: "No hay terminal para confirmar. Pasa --confirm-size <bytes> (mira “bootstick list”).")
    let cliVerbErase = LText(en: "ERASE", pt: "APAGAR", es: "BORRAR")
    let cliVerbUpdate = LText(en: "UPDATE", pt: "ATUALIZAR", es: "ACTUALIZAR")
    let cliConfirmHeader = LText(
        en: "%@: %@ — %@, %@, %@", pt: "%@: %@ — %@, %@, %@", es: "%@: %@ — %@, %@, %@")
    let cliConfirmPrompt = LText(
        en: "To continue, type the disk identifier (%@): ",
        pt: "Para continuar, digite o identificador do disco (%@): ",
        es: "Para continuar, escribe el identificador del disco (%@): ")
    let cliUnnamed = LText(en: "(unnamed)", pt: "(sem nome)", es: "(sin nombre)")
    let cliCancelled = LText(en: "Cancelled.", pt: "Cancelado.", es: "Cancelado.")
    let cliUnknownOption = LText(
        en: "Unknown option: %@", pt: "Opção desconhecida: %@", es: "Opción desconocida: %@")
    let cliOptionNeedsValue = LText(
        en: "The option %@ needs a value.",
        pt: "A opção %@ precisa de um valor.",
        es: "La opción %@ necesita un valor.")

    // MARK: - App: model

    let modeInstall = LText(en: "Install", pt: "Instalar", es: "Instalar")
    let modeUpdate = LText(en: "Update", pt: "Atualizar", es: "Actualizar")
    let appWaitingAuthorization = LText(
        en: "Waiting for your authorization…",
        pt: "Aguardando sua autorização…",
        es: "Esperando tu autorización…")
    let appNoMessage = LText(
        en: "Something went wrong and there was no message.",
        pt: "Algo deu errado e não houve mensagem.",
        es: "Algo salió mal y no hubo mensaje.")

    // MARK: - App: window

    let appTagline = LText(
        en: "Multi-ISO boot drive — Ventoy format, made for the Mac.",
        pt: "Pendrive de boot com várias ISOs — formato Ventoy, feito para o Mac.",
        es: "Unidad de arranque con varias ISO — formato Ventoy, hecha para el Mac.")
    let confirmGeneric = LText(en: "Confirm", pt: "Confirmar", es: "Confirmar")
    let confirmEraseTitle = LText(en: "Erase “%@”?", pt: "Apagar “%@”?", es: "¿Borrar “%@”?")
    let confirmUpdateTitle = LText(en: "Update “%@”?", pt: "Atualizar “%@”?", es: "¿Actualizar “%@”?")
    let confirmUpdateMessage = LText(
        en: "Replaces Ventoy's GRUB and EFI partition. Your ISOs and files stay as they are.",
        pt: "Troca o GRUB e a partição EFI do Ventoy. Suas ISOs e arquivos ficam como estão.",
        es: "Cambia el GRUB y la partición EFI de Ventoy. Tus ISO y archivos se quedan como están.")
    let confirmEraseMessage = LText(
        en:
            "EVERYTHING on %@ (%@, %@) will be erased, and this cannot be undone.%@\nmacOS will ask for your password or Touch ID.",
        pt: "TUDO em %@ (%@, %@) será apagado e não dá para desfazer.%@\nO macOS vai pedir sua senha ou Touch ID.",
        es: "TODO en %@ (%@, %@) se borrará y no se puede deshacer.%@\nmacOS te pedirá tu contraseña o Touch ID.")
    let confirmLostVolumes = LText(
        en: "\nVolumes that will be lost: %@.",
        pt: "\nVolumes que serão perdidos: %@.",
        es: "\nVolúmenes que se perderán: %@.")
    let buttonCancel = LText(en: "Cancel", pt: "Cancelar", es: "Cancelar")
    let buttonEraseAndInstall = LText(en: "Erase and install", pt: "Apagar e instalar", es: "Borrar e instalar")
    let buttonUpdate = LText(en: "Update", pt: "Atualizar", es: "Actualizar")

    // MARK: - App: sections

    let sectionDrive = LText(en: "1. Drive", pt: "1. Pendrive", es: "1. Unidad")
    let sectionAction = LText(en: "2. What to do", pt: "2. O que fazer", es: "2. Qué hacer")
    let sectionVentoy = LText(en: "3. Ventoy", pt: "3. Ventoy", es: "3. Ventoy")
    let drivePlugIn = LText(
        en: "Plug in a USB drive. It shows up here by itself.",
        pt: "Conecte um pendrive USB. Ele aparece aqui sozinho.",
        es: "Conecta una unidad USB. Aparece aquí sola.")
    let driveContains = LText(en: "Contains: %@", pt: "Contém: %@", es: "Contiene: %@")
    let driveContainsUnnamed = LText(
        en: "Contains unnamed partitions", pt: "Contém partições sem nome", es: "Contiene particiones sin nombre")
    let driveEmpty = LText(en: "Empty", pt: "Vazio", es: "Vacía")
    let driveLarge = LText(
        en: "Large disk — make sure it really is a USB drive.",
        pt: "Disco grande — confira se é mesmo um pendrive.",
        es: "Disco grande — comprueba que sea de verdad una unidad USB.")
    let driveBlockUnsupported = LText(
        en: "%@-byte sectors: not supported yet.",
        pt: "Setor de %@ bytes: não suportado ainda.",
        es: "Sectores de %@ bytes: aún no son compatibles.")
    let actionInstallHint = LText(
        en: "Erases everything on the drive and installs Ventoy from scratch.",
        pt: "Apaga tudo no pendrive e instala o Ventoy do zero.",
        es: "Borra todo en la unidad e instala Ventoy desde cero.")
    let volumeName = LText(en: "Volume name", pt: "Nome do volume", es: "Nombre del volumen")
    let reserveStepper = LText(
        en: "Free space reserved at the end: %@ GB",
        pt: "Espaço livre reservado no fim: %@ GB",
        es: "Espacio libre reservado al final: %@ GB")
    let reserveHint = LText(
        en: "Reserved space is useful for Linux persistence or an extra partition later.",
        pt: "Reserva é útil para persistência de Linux ou uma partição extra depois.",
        es: "El espacio reservado sirve para persistencia de Linux o una partición extra después.")
    let actionUpdateHint = LText(
        en: "Replaces only GRUB and the EFI partition. Your ISOs are not touched.",
        pt: "Troca só o GRUB e a partição EFI. Suas ISOs não são tocadas.",
        es: "Cambia solo el GRUB y la partición EFI. Tus ISO no se tocan.")
    let ventoyChecking = LText(
        en: "Looking for the latest version and verifying the SHA-256…",
        pt: "Buscando a versão mais recente e conferindo o SHA-256…",
        es: "Buscando la versión más reciente y comprobando el SHA-256…")
    let ventoyReady = LText(
        en: "Ventoy %@ ready — SHA-256 verified",
        pt: "Ventoy %@ pronto — SHA-256 conferido",
        es: "Ventoy %@ listo — SHA-256 comprobado")
    let ventoyReadyOffline = LText(
        en: "Ventoy %@ ready (local copy, offline)",
        pt: "Ventoy %@ pronto (cópia local, sem internet)",
        es: "Ventoy %@ listo (copia local, sin internet)")
    let buttonRetry = LText(en: "Try again", pt: "Tentar de novo", es: "Intentar de nuevo")
    let buttonInstallOnDrive = LText(
        en: "Install on drive…", pt: "Instalar no pendrive…", es: "Instalar en la unidad…")
    let buttonUpdateDrive = LText(
        en: "Update drive…", pt: "Atualizar pendrive…", es: "Actualizar unidad…")

    // MARK: - App: states

    let runWorking = LText(en: "Working…", pt: "Trabalhando…", es: "Trabajando…")
    let runDoNotRemove = LText(
        en: "Do not remove the drive until it finishes.",
        pt: "Não remova o pendrive até terminar.",
        es: "No quites la unidad hasta que termine.")
    let doneInstalled = LText(en: "Done!", pt: "Pronto!", es: "¡Listo!")
    let doneUpdated = LText(en: "Updated!", pt: "Atualizado!", es: "¡Actualizado!")
    let doneSummary = LText(
        en: "Ventoy %@ on %@.", pt: "Ventoy %@ em %@.", es: "Ventoy %@ en %@.")
    let doneCopyISOs = LText(
        en:
            "Copy your ISOs (.iso, .wim, .img, .vhd…) to the drive's volume. When you boot a PC from it, Ventoy lists them all.",
        pt:
            "Copie suas ISOs (.iso, .wim, .img, .vhd…) para o volume do pendrive. Ao dar boot num PC, o Ventoy lista todas.",
        es:
            "Copia tus ISO (.iso, .wim, .img, .vhd…) al volumen de la unidad. Al arrancar un PC con ella, Ventoy las lista todas."
    )
    let doneAppleSilicon = LText(
        en: "This Mac (Apple Silicon) cannot boot from it; use a PC (x86).",
        pt: "Este Mac (Apple Silicon) não dá boot por ele; use num PC x86.",
        es: "Este Mac (Apple Silicon) no arranca con ella; úsala en un PC x86.")
    let buttonOpenVolume = LText(
        en: "Open the volume in Finder", pt: "Abrir o volume no Finder", es: "Abrir el volumen en Finder")
    let buttonEject = LText(en: "Eject", pt: "Ejetar", es: "Expulsar")
    let buttonBack = LText(en: "Back", pt: "Voltar", es: "Volver")
    let failedTitle = LText(en: "That did not work", pt: "Não deu certo", es: "No funcionó")
    let failedNote = LText(
        en: "Nothing beyond what is described above was changed. If the drive looks odd, run “Install” again.",
        pt: "Nada além do que está descrito acima foi alterado. Se o pendrive ficou estranho, rode “Instalar” de novo.",
        es: "No se cambió nada más que lo descrito arriba. Si la unidad quedó rara, vuelve a ejecutar “Instalar”.")

    // MARK: - FAT16 (the EFI partition)

    let fatNotFAT16 = LText(
        en: "Not a FAT16 volume (%@).", pt: "Não é um volume FAT16 (%@).", es: "No es un volumen FAT16 (%@).")
    let fatCorrupt = LText(
        en: "The FAT16 volume looks damaged: %@.", pt: "O volume FAT16 parece danificado: %@.",
        es: "El volumen FAT16 parece dañado: %@.")
    let fatNotFound = LText(
        en: "File not found in the EFI partition: %@.", pt: "Arquivo não encontrado na partição EFI: %@.",
        es: "Archivo no encontrado en la partición EFI: %@.")
    let fatBadName = LText(
        en: "Invalid or taken file name: %@.", pt: "Nome de arquivo inválido ou já usado: %@.",
        es: "Nombre de archivo no válido o ya usado: %@.")

    // MARK: - GPT, identity and update checks

    let gptBadHeader = LText(
        en: "The GPT header is not valid: %@.", pt: "O cabeçalho GPT não é válido: %@.",
        es: "La cabecera GPT no es válida: %@.")
    let gptBadTable = LText(
        en: "The GPT partition table is not valid: %@.", pt: "A tabela de partições GPT não é válida: %@.",
        es: "La tabla de particiones GPT no es válida: %@.")
    let gptNoSignature = LText(
        en: "no “EFI PART” signature", pt: "sem a assinatura “EFI PART”", es: "sin la firma «EFI PART»")
    let gptHeaderCRC = LText(
        en: "the header's checksum does not match", pt: "o checksum do cabeçalho não confere",
        es: "la suma de comprobación de la cabecera no coincide")
    let gptUnexpectedSizes = LText(
        en: "unexpected number or size of entries", pt: "número ou tamanho de entradas inesperado",
        es: "número o tamaño de entradas inesperado")
    let gptTableCRC = LText(
        en: "the table's checksum does not match", pt: "o checksum da tabela não confere",
        es: "la suma de comprobación de la tabla no coincide")
    let checkGPTTable = LText(en: "GPT table", pt: "Tabela GPT", es: "Tabla GPT")
    let checkDiskUUID = LText(en: "Stick identity", pt: "Identidade do pendrive", es: "Identidad de la unidad")
    let detailGPTOK = LText(
        en: "header, table and backup agree", pt: "cabeçalho, tabela e backup concordam",
        es: "cabecera, tabla y copia de seguridad coinciden")
    let detailGPTBackupBad = LText(
        en: "the backup table at the end of the disk is missing or differs",
        pt: "a tabela de backup no fim do disco está ausente ou diferente",
        es: "la tabla de respaldo al final del disco falta o difiere")
    let detailProtectiveOK = LText(
        en: "protective entry (type EE)", pt: "entrada de proteção (tipo EE)", es: "entrada de protección (tipo EE)")
    let detailProtectiveBad = LText(
        en: "the protective entry does not start at sector 1", pt: "a entrada de proteção não começa no setor 1",
        es: "la entrada de protección no empieza en el sector 1")
    let detailMBROK = LText(en: "valid MBR", pt: "MBR válido", es: "MBR válido")
    let detailDataOKGPT = LText(
        en: "“Ventoy”, starts at 1 MiB", pt: "“Ventoy”, começa em 1 MiB", es: "«Ventoy», empieza en 1 MiB")
    let detailDataBadGPT = LText(
        en: "expected “Ventoy” at 1 MiB; found a partition starting at sector %@",
        pt: "esperado “Ventoy” em 1 MiB; achei uma partição começando no setor %@",
        es: "se esperaba «Ventoy» en 1 MiB; hay una partición que empieza en el sector %@")
    let detailEFIOKGPT = LText(
        en: "“VTOYEFI”, 32 MiB, not automounted", pt: "“VTOYEFI”, 32 MiB, sem montagem automática",
        es: "«VTOYEFI», 32 MiB, sin montaje automático")
    let detailEFIBadGPT = LText(
        en: "expected “VTOYEFI” of 32 MiB inside the disk, with the no-automount attribute",
        pt: "esperado “VTOYEFI” de 32 MiB dentro do disco, com o atributo sem montagem automática",
        es: "se esperaba «VTOYEFI» de 32 MiB dentro del disco, con el atributo sin montaje automático")
    let detailUUIDOK = LText(en: "present", pt: "presente", es: "presente")
    let detailUUIDMissing = LText(
        en: "missing (Windows ISOs may not boot); “Update” creates it",
        pt: "ausente (ISOs do Windows podem não dar boot); “Atualizar” cria",
        es: "falta (las ISO de Windows pueden no arrancar); «Actualizar» la crea")
    let progressUpToDate = LText(
        en: "Already up to date (Ventoy %@). Nothing was written.",
        pt: "Já está atualizado (Ventoy %@). Nada foi gravado.",
        es: "Ya está actualizado (Ventoy %@). No se escribió nada.")

    // MARK: - Copying ISOs

    let copyNotADirectory = LText(
        en: "Not a folder: %@.", pt: "Não é uma pasta: %@.", es: "No es una carpeta: %@.")
    let copyNotAFile = LText(
        en: "Not a regular file: %@.", pt: "Não é um arquivo comum: %@.", es: "No es un archivo normal: %@.")
    let copyNotEnoughSpace = LText(
        en: "Not enough space on the stick: %@ needed, %@ free.",
        pt: "Sem espaço suficiente no pendrive: precisa de %@, há %@ livres.",
        es: "No hay espacio suficiente en la unidad: se necesitan %@, hay %@ libres.")
    let copyVerifyFailed = LText(
        en: "The copy of %@ does not match the original (the stick may be failing). It was removed.",
        pt: "A cópia de %@ não confere com o original (o pendrive pode estar com defeito). Ela foi removida.",
        es: "La copia de %@ no coincide con el original (la unidad puede estar fallando). Se eliminó.")
    let copyCancelled = LText(en: "Copy cancelled.", pt: "Cópia cancelada.", es: "Copia cancelada.")
    let copyIO = LText(en: "Copy failed: %@.", pt: "A cópia falhou: %@.", es: "La copia falló: %@.")
    let copyChanged = LText(
        en: "%@ changed while it was being copied.", pt: "%@ mudou enquanto era copiado.",
        es: "%@ cambió mientras se copiaba.")

    // MARK: - CLI: update, info, copy

    let cliUpdatedFrom = LText(
        en: "Updated Ventoy %@ → %@. The ISOs were preserved.",
        pt: "Ventoy atualizado %@ → %@. As ISOs foram preservadas.",
        es: "Ventoy actualizado %@ → %@. Las ISO se conservaron.")
    let cliUnknownVersion = LText(en: "unknown version", pt: "versão desconhecida", es: "versión desconocida")
    let cliInfoVersion = LText(en: "Ventoy version:     %@", pt: "Versão do Ventoy:   %@", es: "Versión de Ventoy:  %@")
    let cliInfoStyle = LText(en: "Partition style:    %@", pt: "Estilo de partição: %@", es: "Estilo de partición: %@")
    let cliInfoSecureBoot = LText(
        en: "Secure Boot:        %@", pt: "Secure Boot:        %@", es: "Secure Boot:        %@")
    let cliInfoUUID = LText(en: "Stick identity:     %@", pt: "Identidade:         %@", es: "Identidad:         %@")
    let cliInfoReserve = LText(en: "Reserved space:    %@", pt: "Espaço reservado:   %@", es: "Espacio reservado:  %@")
    let cliInfoData = LText(en: "Data partition:    %@", pt: "Partição de dados:  %@", es: "Partición de datos: %@")
    let wordOn = LText(en: "on", pt: "ligado", es: "activado")
    let wordOff = LText(en: "off", pt: "desligado", es: "desactivado")
    let wordPresent = LText(en: "present", pt: "presente", es: "presente")
    let wordMissing = LText(en: "missing", pt: "ausente", es: "ausente")
    let cliCopyNeedsTo = LText(
        en: "Missing --to <folder> (the drive's volume, e.g. /Volumes/Ventoy).",
        pt: "Falta --to <pasta> (o volume do pendrive, ex.: /Volumes/Ventoy).",
        es: "Falta --to <carpeta> (el volumen de la unidad, p. ej. /Volumes/Ventoy).")
    let cliCopyNeedsFiles = LText(
        en: "Missing the files to copy.", pt: "Faltam os arquivos para copiar.", es: "Faltan los archivos que copiar.")
    let cliCopyNotImage = LText(
        en: "Note: %@ is not a type Ventoy lists (iso, wim, img, vhd, vhdx, efi, vtoy). Copying anyway.",
        pt: "Aviso: %@ não é um tipo que o Ventoy lista (iso, wim, img, vhd, vhdx, efi, vtoy). Copiando mesmo assim.",
        es: "Aviso: %@ no es un tipo que Ventoy liste (iso, wim, img, vhd, vhdx, efi, vtoy). Se copia igualmente.")
    let cliCopied = LText(
        en: "✓ %@ (%@) SHA-256 %@", pt: "✓ %@ (%@) SHA-256 %@", es: "✓ %@ (%@) SHA-256 %@")
    let cliCopySkipped = LText(
        en: "↷ %@ already exists (use --overwrite to replace it)",
        pt: "↷ %@ já existe (use --overwrite para substituir)",
        es: "↷ %@ ya existe (usa --overwrite para reemplazarlo)")
    let cliCopyDone = LText(
        en: "%@ copied, %@ skipped.", pt: "%@ copiado(s), %@ ignorado(s).", es: "%@ copiado(s), %@ omitido(s).")
    let cliCopyProgress = LText(
        en: "%@ [%@/%@] %@", pt: "%@ [%@/%@] %@", es: "%@ [%@/%@] %@")
    let cliCopyVerifying = LText(en: "verifying", pt: "conferindo", es: "comprobando")
    let cliCopyCopying = LText(en: "copying", pt: "copiando", es: "copiando")
    let cliBothSecureFlags = LText(
        en: "--secure-boot and --no-secure-boot cannot be used together.",
        pt: "--secure-boot e --no-secure-boot não podem ser usados juntos.",
        es: "--secure-boot y --no-secure-boot no se pueden usar juntos.")
    let cliGPTOnlyInstall = LText(
        en: "--gpt only applies to “install”: an installed drive keeps its partition style.",
        pt: "--gpt só vale para “install”: um pendrive já instalado mantém seu estilo de partição.",
        es: "--gpt solo vale para «install»: una unidad ya instalada conserva su estilo de partición.")

    // MARK: - App: modes, options, copy, settings

    let modeCopy = LText(en: "Copy ISOs", pt: "Copiar ISOs", es: "Copiar ISO")
    let modeSettings = LText(en: "Settings", pt: "Ajustes", es: "Ajustes")
    let optionPartitionTable = LText(en: "Partition table", pt: "Tabela de partições", es: "Tabla de particiones")
    let optionStyleMBR = LText(en: "MBR", pt: "MBR", es: "MBR")
    let optionStyleGPT = LText(en: "GPT", pt: "GPT", es: "GPT")
    let optionStyleHint = LText(
        en: "MBR boots on every PC, up to 2 TB. GPT is needed above 2 TB.",
        pt: "MBR dá boot em qualquer PC, até 2 TB. GPT é necessário acima de 2 TB.",
        es: "MBR arranca en cualquier PC, hasta 2 TB. GPT hace falta por encima de 2 TB.")
    let optionSecureBoot = LText(
        en: "Secure Boot support", pt: "Suporte a Secure Boot", es: "Compatibilidad con Secure Boot")
    let optionSecureBootHint = LText(
        en:
            "On (the default): boots with Secure Boot enabled; you enroll Ventoy's key once. Off: the real GRUB is used, so Secure Boot must be off in the PC's firmware.",
        pt:
            "Ligado (padrão): dá boot com Secure Boot ativo; você registra a chave do Ventoy uma vez. Desligado: usa o GRUB real, então o Secure Boot precisa estar desligado no firmware do PC.",
        es:
            "Activado (por defecto): arranca con Secure Boot activo; registras la clave de Ventoy una vez. Desactivado: se usa el GRUB real, así que Secure Boot debe estar desactivado en el firmware del PC."
    )
    let optionKeep = LText(en: "Keep as is", pt: "Manter como está", es: "Dejar como está")
    let optionOn = LText(en: "On", pt: "Ligado", es: "Activado")
    let optionOff = LText(en: "Off", pt: "Desligado", es: "Desactivado")
    let optionForceUpdate = LText(
        en: "Reinstall the boot files even if the stick is already up to date",
        pt: "Reinstalar os arquivos de boot mesmo que o pendrive já esteja atualizado",
        es: "Reinstalar los archivos de arranque aunque la unidad ya esté actualizada")
    let stickCheck = LText(
        en: "Check the stick (asks for your password)", pt: "Verificar o pendrive (pede sua senha)",
        es: "Comprobar la unidad (pide tu contraseña)")
    let stickChecking = LText(en: "Reading the stick…", pt: "Lendo o pendrive…", es: "Leyendo la unidad…")
    let stickSummary = LText(
        en: "Ventoy %@ · %@ · Secure Boot %@", pt: "Ventoy %@ · %@ · Secure Boot %@",
        es: "Ventoy %@ · %@ · Secure Boot %@")
    let stickNoIdentity = LText(
        en: "No stick identity (Windows ISOs may not boot): an update adds it.",
        pt: "Sem identidade do pendrive (ISOs do Windows podem não dar boot): uma atualização cria.",
        es: "Sin identidad de la unidad (las ISO de Windows pueden no arrancar): una actualización la crea.")
    let stickUpdateAvailable = LText(
        en: "Update available: %@ → %@.", pt: "Atualização disponível: %@ → %@.",
        es: "Actualización disponible: %@ → %@.")
    let stickUpToDate = LText(
        en: "Up to date: nothing to update.", pt: "Em dia: nada a atualizar.", es: "Al día: nada que actualizar.")
    let stickNewer = LText(
        en: "The stick has a newer Ventoy than the downloaded package.",
        pt: "O pendrive tem um Ventoy mais novo que o pacote baixado.",
        es: "La unidad tiene un Ventoy más nuevo que el paquete descargado.")
    let copyChoose = LText(en: "Choose ISOs…", pt: "Escolher ISOs…", es: "Elegir ISO…")
    let copyHint = LText(
        en: "Copies files to the stick's volume, checks each one with SHA-256 and never leaves a half-copied file.",
        pt:
            "Copia arquivos para o volume do pendrive, confere cada um com SHA-256 e nunca deixa um arquivo pela metade.",
        es: "Copia archivos al volumen de la unidad, comprueba cada uno con SHA-256 y nunca deja un archivo a medias.")
    let copyNoFiles = LText(en: "No files chosen.", pt: "Nenhum arquivo escolhido.", es: "Ningún archivo elegido.")
    let copyFilesTotal = LText(
        en: "%@ file(s), %@", pt: "%@ arquivo(s), %@", es: "%@ archivo(s), %@")
    let copyRemove = LText(en: "Remove", pt: "Remover", es: "Quitar")
    let copyOptionOverwrite = LText(
        en: "Replace files with the same name", pt: "Substituir arquivos com o mesmo nome",
        es: "Reemplazar archivos con el mismo nombre")
    let copyOptionVerify = LText(
        en: "Check each copy with SHA-256 (reads it back)", pt: "Conferir cada cópia com SHA-256 (relê o arquivo)",
        es: "Comprobar cada copia con SHA-256 (la vuelve a leer)")
    let copyFolder = LText(
        en: "Folder on the stick (optional)", pt: "Pasta no pendrive (opcional)", es: "Carpeta en la unidad (opcional)")
    let copyFolderHint = LText(
        en: "For example ISO. It is created if it does not exist.",
        pt: "Por exemplo ISO. É criada se não existir.", es: "Por ejemplo ISO. Se crea si no existe.")
    let copyFolderInvalid = LText(
        en: "Use a folder name inside the stick: no “..” and no leading “/”.",
        pt: "Use o nome de uma pasta dentro do pendrive: sem “..” e sem “/” no início.",
        es: "Usa el nombre de una carpeta dentro de la unidad: sin «..» y sin «/» al principio.")
    let copyNoVolume = LText(
        en: "The stick's volume is not mounted. Plug it in and wait for it to show up in Finder.",
        pt: "O volume do pendrive não está montado. Conecte-o e espere aparecer no Finder.",
        es: "El volumen de la unidad no está montado. Conéctala y espera a que aparezca en Finder.")
    let copyFree = LText(en: "Free on the stick: %@", pt: "Livre no pendrive: %@", es: "Libre en la unidad: %@")
    let copyButton = LText(en: "Copy %@ file(s)", pt: "Copiar %@ arquivo(s)", es: "Copiar %@ archivo(s)")
    let buttonCancelCopy = LText(en: "Cancel copy", pt: "Cancelar cópia", es: "Cancelar copia")
    let copyProgressCopying = LText(
        en: "Copying %@ (%@ of %@)…", pt: "Copiando %@ (%@ de %@)…", es: "Copiando %@ (%@ de %@)…")
    let copyProgressVerifying = LText(
        en: "Checking %@ (%@ of %@)…", pt: "Conferindo %@ (%@ de %@)…", es: "Comprobando %@ (%@ de %@)…")
    let copyDoneTitle = LText(en: "Copied", pt: "Copiado", es: "Copiado")
    let copyDoneSummary = LText(
        en: "%@ copied, %@ skipped (already on the stick).",
        pt: "%@ copiado(s), %@ ignorado(s) (já estavam no pendrive).",
        es: "%@ copiado(s), %@ omitido(s) (ya estaban en la unidad).")
    let copyPanelPrompt = LText(en: "Choose", pt: "Escolher", es: "Elegir")
    let copyPanelMessage = LText(
        en: "Choose the ISO and other image files to copy to the stick",
        pt: "Escolha as ISOs e outros arquivos de imagem para copiar ao pendrive",
        es: "Elige las ISO y otros archivos de imagen que copiar a la unidad")
    let settingsHint = LText(
        en: "Edit Ventoy's menu, theme, names, automatic install and persistence (the ventoy.json file on the stick).",
        pt:
            "Edite o menu, o tema, os nomes, a instalação automática e a persistência do Ventoy (o arquivo ventoy.json no pendrive).",
        es:
            "Edita el menú, el tema, los nombres, la instalación automática y la persistencia de Ventoy (el archivo ventoy.json de la unidad)."
    )
    let buttonOpenSettings = LText(en: "Open settings…", pt: "Abrir ajustes…", es: "Abrir ajustes…")
    let buttonClose = LText(en: "Close", pt: "Fechar", es: "Cerrar")
    let doneUpToDate = LText(
        en: "Already up to date (Ventoy %@). Nothing was written.",
        pt: "Já está atualizado (Ventoy %@). Nada foi gravado.",
        es: "Ya está actualizado (Ventoy %@). No se escribió nada.")
    let doneUpdatedFromTo = LText(
        en: "Ventoy %@ → %@ on %@. Your ISOs were not touched.",
        pt: "Ventoy %@ → %@ em %@. Suas ISOs não foram tocadas.",
        es: "Ventoy %@ → %@ en %@. Tus ISO no se tocaron.")
    let doneUpdatedNoCopy = LText(
        en: "Use “Copy ISOs” to add more images.", pt: "Use “Copiar ISOs” para adicionar mais imagens.",
        es: "Usa «Copiar ISO» para añadir más imágenes.")

    let copyNotImage = LText(
        en: "Ventoy does not list this file type (iso, wim, img, vhd, vhdx, efi, vtoy).",
        pt: "O Ventoy não lista este tipo de arquivo (iso, wim, img, vhd, vhdx, efi, vtoy).",
        es: "Ventoy no lista este tipo de archivo (iso, wim, img, vhd, vhdx, efi, vtoy).")
    let copyResultLine = LText(
        en: "%@ — SHA-256 %@", pt: "%@ — SHA-256 %@", es: "%@ — SHA-256 %@")
    let copyShowInFinder = LText(
        en: "Show the files in Finder", pt: "Mostrar os arquivos no Finder", es: "Mostrar los archivos en Finder")
    let confirmUpdateForce = LText(
        en: "The boot files will be rewritten even if the stick is already up to date.",
        pt: "Os arquivos de boot serão regravados mesmo que o pendrive já esteja atualizado.",
        es: "Los archivos de arranque se reescribirán aunque la unidad ya esté actualizada.")

    let copyFolderPlaceholder = LText(en: "ISO", pt: "ISO", es: "ISO")

    // MARK: - Boot menu look (BootTheme)

    let themeResourcesMissing = LText(
        en: "The boot menu theme files were not found next to the program.",
        pt: "Os arquivos do tema do menu de boot não foram encontrados junto ao programa.",
        es: "No se encontraron los archivos del tema del menú de arranque junto al programa.")
    let themeIO = LText(
        en: "Could not write the boot menu theme: %@",
        pt: "Não foi possível gravar o tema do menu de boot: %@",
        es: "No se pudo escribir el tema del menú de arranque: %@")
    let themeModified = LText(en: "modified", pt: "modificado", es: "modificado")
    let progressStyling = LText(
        en: "Applying the BootStick boot menu…",
        pt: "Aplicando o menu de boot BootStick…",
        es: "Aplicando el menú de arranque BootStick…")
    let cliThemeNeedsVolume = LText(
        en: "Say which mounted drive to use: bootstick theme /Volumes/Ventoy",
        pt: "Diga qual pendrive montado usar: bootstick theme /Volumes/Ventoy",
        es: "Indique qué unidad montada usar: bootstick theme /Volumes/Ventoy")
    let cliThemeNotVentoy = LText(
        en: "%@ does not look like a Ventoy drive (there is no /ventoy folder).",
        pt: "%@ não parece um pendrive Ventoy (não há a pasta /ventoy).",
        es: "%@ no parece una unidad Ventoy (no existe la carpeta /ventoy).")
    let cliThemeApplied = LText(
        en: "BootStick boot menu applied to %@ (%@ files, %@ image lines).",
        pt: "Menu de boot BootStick aplicado em %@ (%@ arquivos, %@ linhas de informação).",
        es: "Menú de arranque BootStick aplicado en %@ (%@ archivos, %@ líneas de datos).")
    let cliThemeRefreshed = LText(
        en: "Image info updated: %@ lines.",
        pt: "Informações das imagens atualizadas: %@ linhas.",
        es: "Datos de las imágenes actualizados: %@ líneas.")
    let cliThemeRemoved = LText(
        en: "BootStick boot menu removed from %@.",
        pt: "Menu de boot BootStick removido de %@.",
        es: "Menú de arranque BootStick quitado de %@.")
    let cliThemeNote = LText(
        en: "Note: the BootStick boot menu was not applied (%@). The drive works with Ventoy's own menu.",
        pt: "Nota: o menu de boot BootStick não foi aplicado (%@). O pendrive funciona com o menu original do Ventoy.",
        es: "Nota: no se aplicó el menú de arranque BootStick (%@). La unidad funciona con el menú original de Ventoy.")
    let cliInfoRefreshNote = LText(
        en: "Note: image info on the boot menu was not updated (%@).",
        pt: "Nota: as informações das imagens no menu de boot não foram atualizadas (%@).",
        es: "Nota: no se actualizaron los datos de las imágenes del menú de arranque (%@).")

    // MARK: - Credits

    let basedOnVentoy = LText(
        en: "Based on Ventoy", pt: "Baseado no Ventoy", es: "Basado en Ventoy")
    let basedOnVentoyDetail = LText(
        en:
            "BootStick builds and updates Ventoy-format drives from macOS. Ventoy, by longpanda, does the actual booting. Ventoy is free software under the GPL-3.0 license: www.ventoy.net",
        pt:
            "O BootStick cria e atualiza pendrives no formato Ventoy a partir do macOS. O Ventoy, de longpanda, faz a inicialização de fato. O Ventoy é software livre sob a licença GPL-3.0: www.ventoy.net",
        es:
            "BootStick crea y actualiza unidades en formato Ventoy desde macOS. Ventoy, de longpanda, es quien arranca de verdad. Ventoy es software libre con licencia GPL-3.0: www.ventoy.net"
    )
    let aboutFonts = LText(
        en: "Boot menu fonts: Inter and Montserrat (SIL Open Font License).",
        pt: "Fontes do menu de boot: Inter e Montserrat (SIL Open Font License).",
        es: "Fuentes del menú de arranque: Inter y Montserrat (SIL Open Font License).")
    let settingsApplyLook = LText(
        en: "Apply the BootStick boot menu look",
        pt: "Aplicar o visual BootStick no menu de boot",
        es: "Aplicar el aspecto BootStick al menú de arranque")
    let settingsRefreshInfo = LText(
        en: "Refresh the image info line",
        pt: "Atualizar a linha de informações das imagens",
        es: "Actualizar la línea de datos de las imágenes")
    let settingsLookHint = LText(
        en:
            "The info line under the boot menu (architecture, type, size, date) is written by BootStick: refresh it after you add ISOs without the Copy tab.",
        pt:
            "A linha de informações sob o menu de boot (arquitetura, tipo, tamanho, data) é escrita pelo BootStick: atualize depois de adicionar ISOs sem usar a aba Copiar.",
        es:
            "La línea de datos bajo el menú de arranque (arquitectura, tipo, tamaño, fecha) la escribe BootStick: actualícela tras añadir ISO sin usar la pestaña Copiar."
    )
    let settingsLookApplied = LText(
        en: "Boot menu look applied (%@ image lines).",
        pt: "Visual do menu de boot aplicado (%@ linhas de imagens).",
        es: "Aspecto del menú de arranque aplicado (%@ líneas de imágenes).")
    let settingsInfoRefreshed = LText(
        en: "Image info updated (%@ lines).",
        pt: "Informações das imagens atualizadas (%@ linhas).",
        es: "Datos de las imágenes actualizados (%@ líneas).")
    let aboutMenuItem = LText(en: "About BootStick", pt: "Sobre o BootStick", es: "Acerca de BootStick")

    let rawBlockedByPrivacy = LText(
        en:
            "Could not open %@: %@. macOS blocked the disk even with administrator rights. Turn on BootStick (or the terminal running it) in System Settings > Privacy & Security > %@, quit and reopen it, and try again.",
        pt:
            "Não consegui abrir %@: %@. O macOS bloqueou o disco mesmo com direitos de administrador. Ative o BootStick (ou o terminal que o executa) em Ajustes do Sistema > Privacidade e Segurança > %@, feche e abra de novo, e tente outra vez.",
        es:
            "No pude abrir %@: %@. macOS bloqueó el disco incluso con derechos de administrador. Active BootStick (o el terminal que lo ejecuta) en Ajustes del Sistema > Privacidad y seguridad > %@, ciérrelo, ábralo de nuevo e inténtelo otra vez."
    )
    let privacyPaneName = LText(en: "Full Disk Access", pt: "Acesso Total ao Disco", es: "Acceso total al disco")
    let buttonOpenPrivacy = LText(
        en: "Open Full Disk Access settings",
        pt: "Abrir os ajustes de Acesso Total ao Disco",
        es: "Abrir los ajustes de Acceso total al disco")

    let cliBasedOn = LText(
        en: "Based on Ventoy (https://www.ventoy.net).",
        pt: "Baseado no Ventoy (https://www.ventoy.net).",
        es: "Basado en Ventoy (https://www.ventoy.net).")
}

extension Strings {
    /// Every text, by property name (for the tests that check translations).
    var all: [(name: String, text: LText)] {
        Mirror(reflecting: self).children.compactMap { child in
            guard let name = child.label, let text = child.value as? LText else { return nil }
            return (name, text)
        }
    }
}
