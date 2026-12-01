import UniformTypeIdentifiers
import SwiftUI

// MARK: - Compress

struct CompressView: View {
    @Bindable var model: CompressModel
    private let tool = Tool.compress

    var body: some View {
        ToolPage(tool: tool) {
            FilePicker(store: model.store, tool: tool, title: "Küçültülecek PDF'leri buraya sürükleyin",
                       subtitle: "Birden fazla PDF seçebilirsiniz · Orijinal dosyalar değişmez")

            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(text: "Sıkıştırma seviyesi")
                HStack(spacing: 12) {
                    ForEach(CompressionLevel.allCases) { level in
                        ChoiceCard(title: level.title, subtitle: level.subtitle, selected: model.level == level, tint: tool.tint) {
                            model.level = level
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)

                Toggle(isOn: $model.scanMode) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Taranmış belge modu").fontWeight(.medium)
                        Text("Her sayfayı görüntüye çevirerek tarama ve fotoğraf içeren PDF'lerde çok daha fazla küçültür. Metin seçilemez hale gelir.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .tint(tool.tint)
                .padding(.top, 4)

                if model.level == .balanced && !model.scanMode {
                    Banner(text: "Makul seçenek dosyayı bozmadan küçültmeyi hedefler. Zaten optimize edilmiş PDF'lerde boyut her zaman azalmayabilir; bu durumda yeni dosya oluşturulmaz.")
                } else {
                    Banner(text: "Sıkıştırmayı artırmak görüntü kalitesini düşürebilir. Sonucu kontrol etmeden orijinal dosyayı silmeyin.",
                           symbol: "exclamationmark.triangle.fill", color: .orange)
                }
            }
            .card()

            ResultsView(job: model.job, tint: tool.tint)
        } bar: {
            ActionBar(job: model.job, tool: tool, title: "PDF Küçült",
                      info: model.store.files.isEmpty ? "PDF ekleyin" : "\(model.store.files.count) PDF · \(formatBytes(model.store.totalSize))",
                      disabled: model.store.files.isEmpty, action: model.start)
        }
        .animation(.snappy, value: model.store.files.count)
        .animation(.snappy, value: model.job.results.count)
    }
}

// MARK: - Images → PDF

struct ImagesView: View {
    @Bindable var model: ImagesModel
    private let tool = Tool.imagesToPDF

    var body: some View {
        ToolPage(tool: tool) {
            FilePicker(store: model.store, tool: tool, title: "Resimleri buraya sürükleyin",
                       subtitle: "JPG, PNG, WEBP, HEIC, TIFF, GIF, BMP · Sırayı sürükleyerek değiştirin",
                       listTitle: "Sayfa sırası", reorderable: true)

            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(text: "Sayfa ayarları")
                OptionRow(label: "Sayfa boyutu") {
                    Picker("", selection: $model.options.pageSize) {
                        ForEach(PageSize.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 420)
                }
                OptionRow(label: "Yönlendirme") {
                    Picker("", selection: $model.options.orientation) {
                        ForEach(PageOrientation.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 300)
                    .disabled(model.options.pageSize == .fit)
                }
                OptionRow(label: "Kenar boşluğu") {
                    Picker("", selection: $model.options.margin) {
                        ForEach(PageMargin.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 300)
                }
                OptionRow(label: "Görüntü kalitesi") {
                    Picker("", selection: $model.options.quality) {
                        ForEach(ImageQuality.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 420)
                }
                OptionRow(label: "Dosya adı") {
                    TextField(model.store.files.first.map { Output.baseName($0.url) } ?? "Belge", text: $model.outputName)
                        .textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                    Text(".pdf").foregroundStyle(.secondary)
                }
                Divider()
                PageNumberOptions(numbering: $model.numbering, tint: tool.tint)
            }
            .card()

            ResultsView(job: model.job, tint: tool.tint)
        } bar: {
            ActionBar(job: model.job, tool: tool, title: "PDF Oluştur",
                      info: model.store.files.isEmpty ? "Resim ekleyin" : "\(model.store.totalPages) sayfa oluşturulacak",
                      disabled: model.store.files.isEmpty, action: model.start)
        }
        .animation(.snappy, value: model.store.files.count)
    }
}

// MARK: - PDF'e Dönüştür / Office'ten PDF'e

struct ConvertView: View {
    @Bindable var model: ConvertModel
    let tool: Tool
    @AppStorage(SettingsKey.useInstalledOffice) private var useInstalledOffice = true

    private var many: Bool { model.store.files.count > 1 }

    var body: some View {
        ToolPage(tool: tool) {
            if tool == .convert {
                FilePicker(store: model.store, tool: tool, title: "Dosyaları buraya sürükleyin",
                           subtitle: "PDF, Word, Excel, PowerPoint, UDF, JPG, PNG, TIFF… karışık olabilir · Sırayı sürükleyerek değiştirin",
                           listTitle: "Belge sırası", reorderable: true)
            } else {
                FilePicker(store: model.store, tool: tool, title: "Office dosyalarını buraya sürükleyin",
                           subtitle: "Word (.docx, .doc, .rtf, .odt), Excel (.xlsx, .xls, .ods) ve PowerPoint (.pptx, .ppt, .odp)",
                           listTitle: "Belge sırası", reorderable: true)
            }

            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(text: "Çıktı")
                Toggle(isOn: $model.merge) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tek PDF'te birleştir").fontWeight(.medium)
                        Text(model.merge ? "Tüm dosyalar listedeki sırayla tek bir PDF olur." : "Her dosya için ayrı bir PDF oluşturulur (PDF'ler olduğu gibi kalır).")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .tint(tool.tint)
                .disabled(!many)

                if model.merge && many {
                    OptionRow(label: "Dosya adı") {
                        TextField(model.store.files.first.map { Output.baseName($0.url) } ?? "Belge", text: $model.outputName)
                            .textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                        Text(".pdf").foregroundStyle(.secondary)
                    }
                }
                Divider()
                PageNumberOptions(numbering: $model.numbering, tint: tool.tint)
                Divider()
                if model.hasImages {
                    OptionRow(label: "Resim sayfaları") {
                        Picker("", selection: $model.imagePage) {
                            Text("A4").tag(PageSize.a4)
                            Text("Resme göre").tag(PageSize.fit)
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 220)
                    }
                }
                Banner(text: useInstalledOffice
                       ? "Office dosyaları bu Mac'te Microsoft Office veya LibreOffice varsa onunla birebir çevrilir; ilk seferde macOS izin isteyebilir. Yoksa Word (.docx) dosyaları yerleşik dönüştürücüyle çevrilir. Hiçbir dosya internete gönderilmez."
                       : "Office dosyaları yalnızca yerleşik dönüştürücüyle çevrilir (Word .docx). Excel, PowerPoint ve eski biçimler için Ayarlar'dan kurulu Office kullanımını açın.")
            }
            .card()

            ResultsView(job: model.job, tint: tool.tint)
        } bar: {
            ActionBar(job: model.job, tool: tool, title: model.merge && many ? "Birleştir ve PDF Yap" : "PDF'e Çevir",
                      info: model.store.files.isEmpty ? "Dosya ekleyin" : "\(model.store.files.count) dosya",
                      disabled: model.store.files.isEmpty, action: model.start)
        }
        .animation(.snappy, value: model.store.files.count)
    }
}

// MARK: - XFA form → PDF

struct XFAView: View {
    @Bindable var model: XFAModel
    private let tool = Tool.xfaToPDF

    var body: some View {
        ToolPage(tool: tool) {
            FilePicker(store: model.store, tool: tool, title: "XFA formlarını buraya sürükleyin",
                       subtitle: "Dinamik XFA içeren PDF dosyaları · Her form ayrı bir normal PDF olur",
                       listTitle: "Formlar")

            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(text: "Çıktı")
                PageNumberOptions(numbering: $model.numbering, tint: tool.tint)
                Banner(text: "Form, doldurulmuş bilgileriyle birlikte sayfa sayfa çizilir ve her PDF okuyucuda açılan normal bir PDF olarak kaydedilir; metin seçilebilir kalır. Çıkan PDF'te alanlar artık doldurulamaz. Formun kendi düğmeleri gizlenir; form içindeki hesaplama betikleri çalıştırılmaz. Orijinal form değişmez.")
            }
            .card()

            ResultsView(job: model.job, tint: tool.tint)
        } bar: {
            ActionBar(job: model.job, tool: tool, title: "Normal PDF'e Çevir",
                      info: model.store.files.isEmpty ? "XFA formu ekleyin" : "\(model.store.files.count) form",
                      disabled: model.store.files.isEmpty, action: model.start)
        }
        .animation(.snappy, value: model.store.files.count)
    }
}

// MARK: - PDF / Word → UDF

struct ToUDFView: View {
    @Bindable var model: ToUDFModel
    private let tool = Tool.toUDF

    var body: some View {
        ToolPage(tool: tool) {
            FilePicker(store: model.store, tool: tool, title: "PDF veya Word dosyalarını buraya sürükleyin",
                       subtitle: "PDF, Word (.docx, .doc), RTF ve ODT · Her dosya ayrı bir UDF olur",
                       listTitle: "Dosyalar")

            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(text: "Çıktı")
                if model.hasPDF {
                    OptionRow(label: "PDF dosyaları") {
                        Picker("", selection: $model.pdfMode) {
                            Text("Düzenlenebilir metin").tag(UDFMaker.PDFMode.text)
                            Text("Birebir görünüm (resim)").tag(UDFMaker.PDFMode.pages)
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 380)
                    }
                }
                Banner(text: model.pdfMode == .pages && model.hasPDF
                       ? "Her PDF sayfası UDF'ye resim olarak konur: görünüm birebir aynı kalır, ancak metin UYAP'ta düzenlenemez."
                       : "Yazı tipleri, boyutlar, kalın/italik/altı çizili, renkler, hizalama, girintiler, satır aralığı, sekmeler, listeler, tablolar, resimler, antet, üst/alt bilgi ve sayfa numaraları korunur. PDF'teki dipnotlar belgenin sonuna alınır; taranmış sayfalar resim olarak eklenir. .doc, .rtf ve .odt için Microsoft Word veya LibreOffice gerekir.")
                Banner(text: "UDF dosyasını UYAP'a göndermeden önce UYAP Doküman Editörü'nde açıp kontrol edin.")
            }
            .card()

            ResultsView(job: model.job, tint: tool.tint)
        } bar: {
            ActionBar(job: model.job, tool: tool, title: "UDF'ye Çevir",
                      info: model.store.files.isEmpty ? "Dosya ekleyin" : "\(model.store.files.count) dosya",
                      disabled: model.store.files.isEmpty, action: model.start)
        }
        .animation(.snappy, value: model.store.files.count)
    }
}

// MARK: - UDF → PDF / Word

struct UDFView: View {
    @Bindable var model: UDFModel
    private let tool = Tool.udfToPDF
    private var word: Bool { model.format == .docx }
    private var kind: String { word ? "Word" : "PDF" }

    var body: some View {
        ToolPage(tool: tool) {
            FilePicker(store: model.store, tool: tool, title: "UDF dosyalarını buraya sürükleyin",
                       subtitle: "UYAP belgeleri · Birden fazla seçip sırayı sürükleyerek değiştirebilirsiniz",
                       listTitle: "Belge sırası", reorderable: true)

            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(text: "Çıktı")
                OptionRow(label: "Biçim") {
                    Picker("Biçim", selection: $model.format) {
                        Text("PDF").tag(UDFModel.Format.pdf)
                        Text("Word (.docx)").tag(UDFModel.Format.docx)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
                }
                Toggle(isOn: $model.merge) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tek \(kind) dosyasında birleştir").fontWeight(.medium)
                        Text(model.merge ? "Tüm UDF'ler listedeki sırayla tek bir \(kind) dosyası olur." : "Her UDF için ayrı bir \(kind) dosyası oluşturulur.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .tint(tool.tint)
                .disabled(model.store.files.count < 2)

                if model.merge && model.store.files.count > 1 {
                    OptionRow(label: "Dosya adı") {
                        TextField(model.store.files.first.map { Output.baseName($0.url) } ?? "Belge", text: $model.outputName)
                            .textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                        Text(word ? ".docx" : ".pdf").foregroundStyle(.secondary)
                    }
                }
                if !word {
                    Divider()
                    PageNumberOptions(numbering: $model.numbering, tint: tool.tint)
                }
                Banner(text: word
                       ? "Word'de düzenlenebilir belge oluşur: yazı tipleri, hizalama, girintiler, sekmeler, tablolar, resimler, üst/alt bilgi ve canlı sayfa numaraları korunur; antet her sayfada metnin arkasında durur. Liste numaraları UYAP'taki gibi (a, b, c, ç…) metin olarak yazılır. Satır kırılımları Word'ün yazı ölçülerine göre biraz değişebilir."
                       : "Yazı tipi, kalın/italik/altı çizili metin, hizalama, girintiler, sekmeler, tablolar, antetli kağıt (arka plan), üst/alt bilgi ve sayfa numaraları korunur. Metin PDF'te seçilebilir kalır.")
            }
            .card()

            ResultsView(job: model.job, tint: tool.tint)
        } bar: {
            ActionBar(job: model.job, tool: tool, title: model.merge && model.store.files.count > 1 ? "Birleştir ve \(kind) Yap" : "\(word ? "Word'e" : "PDF'e") Çevir",
                      info: model.store.files.isEmpty ? "UDF ekleyin" : "\(model.store.files.count) UDF",
                      disabled: model.store.files.isEmpty, action: model.start)
        }
        .animation(.snappy, value: model.store.files.count)
    }
}

// MARK: - Merge

struct MergeView: View {
    @Bindable var model: MergeModel
    private let tool = Tool.merge

    var body: some View {
        ToolPage(tool: tool) {
            FilePicker(store: model.store, tool: tool, title: "Birleştirilecek PDF'leri sürükleyin",
                       subtitle: "En az iki PDF · Sırayı sürükleyerek değiştirin",
                       listTitle: "Birleştirme sırası", reorderable: true)

            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(text: "Çıktı")
                OptionRow(label: "Dosya adı") {
                    TextField("Birleştirilmiş belge", text: $model.outputName)
                        .textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                    Text(".pdf").foregroundStyle(.secondary)
                }
                Divider()
                PageNumberOptions(numbering: $model.numbering, tint: tool.tint)
            }
            .card()

            ResultsView(job: model.job, tint: tool.tint)
        } bar: {
            ActionBar(job: model.job, tool: tool, title: "Birleştir",
                      info: model.store.files.count < 2 ? "En az iki PDF ekleyin" : "\(model.store.files.count) dosya · \(model.store.totalPages) sayfa",
                      disabled: model.store.files.count < 2, action: model.start)
        }
        .animation(.snappy, value: model.store.files.count)
    }
}

// MARK: - Split

struct SplitView: View {
    @Bindable var model: SplitModel
    private let tool = Tool.split

    var body: some View {
        ToolPage(tool: tool) {
            FilePicker(store: model.store, tool: tool, title: "Bölünecek PDF'i sürükleyin",
                       subtitle: "Tek dosya", multiple: false)

            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(text: "Bölme yöntemi")
                Picker("", selection: $model.mode) {
                    ForEach(SplitModel.Mode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 420)

                switch model.mode {
                case .eachPage:
                    Text("Her sayfa ayrı bir PDF dosyası olarak yeni bir klasöre kaydedilir.")
                        .foregroundStyle(.secondary)
                case .ranges:
                    OptionRow(label: "Sayfalar") {
                        TextField("Örn. 1-3, 5, 8-10", text: $model.ranges)
                            .textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                    }
                    Toggle("Her aralığı ayrı dosya yap", isOn: $model.separateRanges)
                        .toggleStyle(.switch).tint(tool.tint)
                    Text(model.separateRanges ? "Virgülle ayrılan her aralık ayrı PDF olur." : "Seçilen tüm sayfalar tek bir PDF'te toplanır.")
                        .font(.caption).foregroundStyle(.secondary)
                case .every:
                    OptionRow(label: "Sayfa sayısı") {
                        Stepper(value: $model.every, in: 1...999) {
                            Text("Her \(model.every) sayfada bir yeni dosya").monospacedDigit()
                        }
                    }
                }
            }
            .card()

            ResultsView(job: model.job, tint: tool.tint)
        } bar: {
            ActionBar(job: model.job, tool: tool, title: "Böl",
                      info: model.store.files.first.map { "\($0.pageCount) sayfa" } ?? "PDF ekleyin",
                      disabled: model.store.files.isEmpty || (model.mode == .ranges && model.ranges.trimmingCharacters(in: .whitespaces).isEmpty),
                      action: model.start)
        }
    }
}

// MARK: - PDF → images

struct PDFToImagesView: View {
    @Bindable var model: PDFToImagesModel
    private let tool = Tool.pdfToImages

    var body: some View {
        ToolPage(tool: tool) {
            FilePicker(store: model.store, tool: tool, title: "PDF'leri buraya sürükleyin",
                       subtitle: "Her PDF için ayrı bir görsel klasörü oluşturulur")

            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(text: "Görsel ayarları")
                OptionRow(label: "Biçim") {
                    Picker("", selection: $model.format) {
                        ForEach(PDFEngine.ImageFormat.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 200)
                }
                OptionRow(label: "Çözünürlük") {
                    Picker("", selection: $model.dpi) {
                        Text("72 DPI · Ekran").tag(72.0)
                        Text("150 DPI · Standart").tag(150.0)
                        Text("300 DPI · Baskı").tag(300.0)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 420)
                }
            }
            .card()

            ResultsView(job: model.job, tint: tool.tint)
        } bar: {
            ActionBar(job: model.job, tool: tool, title: "Görsellere Dönüştür",
                      info: model.store.files.isEmpty ? "PDF ekleyin" : "\(model.store.totalPages) sayfa dışa aktarılacak",
                      disabled: model.store.files.isEmpty, action: model.start)
        }
        .animation(.snappy, value: model.store.files.count)
    }
}

// MARK: - Protect

struct ProtectView: View {
    @Bindable var model: ProtectModel
    private let tool = Tool.protect

    var body: some View {
        ToolPage(tool: tool) {
            FilePicker(store: model.store, tool: tool, title: "PDF'leri buraya sürükleyin",
                       subtitle: "Aynı şifre seçilen tüm dosyalara uygulanır")

            VStack(alignment: .leading, spacing: 16) {
                Picker("", selection: $model.mode) {
                    ForEach(ProtectModel.Mode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 280)

                if model.mode == .encrypt {
                    OptionRow(label: "Açılış şifresi") {
                        SecureField("Şifre", text: $model.password).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                    }
                    OptionRow(label: "Şifre (tekrar)") {
                        SecureField("Şifreyi tekrar girin", text: $model.confirm).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                        if !model.confirm.isEmpty && model.confirm != model.password {
                            Label("Eşleşmiyor", systemImage: "xmark.circle.fill").foregroundStyle(.red).font(.caption)
                        }
                    }
                    OptionRow(label: "Sahip şifresi") {
                        SecureField("İsteğe bağlı", text: $model.ownerPassword).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                    }
                    Banner(text: "Şifreyi unutursanız dosya açılamaz; şifre hiçbir yerde saklanmaz. Orijinal dosyanız şifresiz olarak yerinde kalır.",
                           symbol: "key.fill", color: .orange)
                } else {
                    OptionRow(label: "Mevcut şifre") {
                        SecureField("PDF'in şifresi", text: $model.password).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                    }
                    Text("Şifresini bildiğiniz PDF'lerin şifresiz bir kopyası oluşturulur.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .card()

            ResultsView(job: model.job, tint: tool.tint)
        } bar: {
            ActionBar(job: model.job, tool: tool, title: model.mode == .encrypt ? "Şifrele" : "Şifreyi Kaldır",
                      info: model.store.files.isEmpty ? "PDF ekleyin" : "\(model.store.files.count) PDF",
                      disabled: !model.canStart, action: model.start)
        }
    }
}

// MARK: - Shared picker

/// Big drop zone while empty; file list plus a compact "add more" zone afterwards.
struct FilePicker: View {
    let store: FileStore
    let tool: Tool
    let title: String
    let subtitle: String
    var multiple = true
    var listTitle = "Dosyalar"
    var reorderable = false

    private var types: [UTType] {
        switch store.kind {
        case .pdf: return FileTypes.pdf
        case .image: return FileTypes.images
        case .udf: return FileTypes.udf
        case .office: return FileTypes.office
        case .any: return FileTypes.convertible
        case .udfSource: return FileTypes.pdf + ["doc", "docx", "rtf", "odt"].compactMap { UTType(filenameExtension: $0) }
        }
    }

    var body: some View {
        if store.files.isEmpty {
            DropZone(title: title, subtitle: subtitle + "\nveya seçmek için tıklayın", types: types,
                     multiple: multiple, tint: tool.tint) { store.add($0) }
        } else {
            FileListCard(store: store, tint: tool.tint, reorderable: reorderable, title: listTitle)
            DropZone(title: multiple ? "Daha fazla ekle" : "Başka bir dosya seç",
                     subtitle: "Sürükleyip bırakın veya tıklayın", types: types,
                     multiple: multiple, compact: true, tint: tool.tint) { store.add($0) }
        }
    }
}
