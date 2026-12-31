import 'package:flutter/material.dart' as material;

/// Indonesian-first UI translation for application-owned labels.
/// User-authored project names, media names and text content opt out with
/// [Text.translate] so their contents are never silently rewritten.
String translateUiText(String value) {
  const batchDeletePrefix = 'Batch delete selesai. ';
  const batchDeleteSuffix = ' klip terkunci dilewati.';
  if (value.startsWith(batchDeletePrefix) &&
      value.endsWith(batchDeleteSuffix)) {
    final lockedCount = value.substring(
      batchDeletePrefix.length,
      value.length - batchDeleteSuffix.length,
    );
    return 'Penghapusan massal selesai. ' + lockedCount +
        ' klip terkunci dilewati.';
  }

  final translated = _id[value];
  if (translated != null) return translated;

  final projectCount = RegExp(r'^(\d+) PROJECTS$').firstMatch(value);
  if (projectCount != null) {
    return projectCount.group(1)! + ' PROYEK';
  }

  final assetCount = RegExp(r'^PROJECT ASSETS • (\d+)$').firstMatch(value);
  if (assetCount != null) {
    return 'ASET PROYEK • ' + assetCount.group(1)!;
  }

  final projectStats = RegExp(
    r'^(.+) × (.+)  •  (.+) sec  •  (.+) fps  •  (\d+) tracks  •  (\d+) clips$',
  ).firstMatch(value);
  if (projectStats != null) {
    return projectStats.group(1)! + ' × ' + projectStats.group(2)! +
        '  •  ' + projectStats.group(3)! + ' dtk' +
        '  •  ' + projectStats.group(4)! + ' FPS' +
        '  •  ' + projectStats.group(5)! + ' jalur' +
        '  •  ' + projectStats.group(6)! + ' klip';
  }

  final resolution = RegExp(
    r'^(Full HD|HD|4K) · (Landscape|Portrait) · ([0-9:]+) · (\d+)×(\d+)$',
  ).firstMatch(value);
  if (resolution != null) {
    final orientation =
        resolution.group(2) == 'Portrait' ? 'Potret' : 'Lanskap';
    return resolution.group(1)! + ' · ' + orientation + ' · ' +
        resolution.group(3)! + ' · ' + resolution.group(4)! + '×' +
        resolution.group(5)!;
  }

  final transition = RegExp(r'^(.+) transition$').firstMatch(value);
  if (transition != null) return 'Transisi ' + transition.group(1)!;

  if (value.startsWith('Gagal membuka project:')) {
    return value.replaceFirst('Gagal membuka project:', 'Gagal membuka proyek:');
  }
  if (value.startsWith('Gagal menyimpan project:')) {
    return value.replaceFirst('Gagal menyimpan project:', 'Gagal menyimpan proyek:');
  }
  if (value.startsWith('Import media gagal:')) {
    return value.replaceFirst('Import media gagal:', 'Impor media gagal:');
  }
  if (value.startsWith('Project tersimpan:')) {
    return value.replaceFirst('Project tersimpan:', 'Proyek tersimpan:');
  }
  if (value.startsWith('Attributes ditempel ke ')) {
    return value.replaceFirst('Attributes ditempel ke ', 'Atribut diterapkan ke ');
  }
  if (value.startsWith('6 transform keyframes tersimpan di frame ')) {
    return value.replaceFirst(
      '6 transform keyframes tersimpan di frame ',
      '6 keyframe transform disimpan pada frame ',
    );
  }
  if (value.startsWith('Batch delete selesai.')) {
    return value.replaceFirst('Batch delete selesai.', 'Penghapusan massal selesai.');
  }
  if (value.startsWith('Compatible with: ')) {
    return value.replaceFirst('Compatible with: ', 'Kompatibel dengan: ');
  }
  if (value.startsWith('Preset only applies to ')) {
    return value.replaceFirst('Preset only applies to ', 'Preset hanya berlaku untuk ');
  }
  if (value.startsWith('Manifest data: ')) {
    return value.replaceFirst('Manifest data: ', 'Data manifes: ');
  }
  if (value.startsWith('Start  ') &&
      value.contains('End  ') &&
      value.contains('Duration  ')) {
    return value.replaceFirst('Start  ', 'Mulai  ')
        .replaceFirst('s     End  ', ' dtk     Selesai  ')
        .replaceFirst('s     Duration  ', ' dtk     Durasi  ');
  }
  if (value.startsWith('NO ') &&
      value.contains(' CLIPS YET • USE THE TOOLBAR BELOW')) {
    final category = value.substring(3, value.indexOf(' CLIPS YET'));
    return 'BELUM ADA KLIP ' + category.toUpperCase() +
        ' • GUNAKAN BILAH ALAT DI BAWAH';
  }
  return value;
}

const Map<String, String> _id = {
  // Home and project library.
  'YOUR CREATIVE STUDIO': 'STUDIO KREATIF ANDA',
  'YOUR WORKSPACE': 'RUANG KERJA ANDA',
  'MAKE EVERY FRAME COUNT': 'JADIKAN SETIAP FRAME BERARTI',
  'Ready to get started?': 'Siap mulai berkarya?',
  'Create New Project': 'Buat Proyek Baru',
  'Create a project': 'Buat proyek',
  'A fresh space for every idea.': 'Ruang baru untuk setiap ide.',
  'Made for motion.': 'Dibuat untuk bergerak.',
  'Your next edit starts here': 'Proyek berikutnya dimulai di sini',
  'Your next edit starts here.': 'Proyek berikutnya dimulai di sini.',
  'Create a project and it will appear here automatically.':
      'Buat proyek dan proyek tersebut akan muncul di sini secara otomatis.',
  'Recent projects': 'Proyek terbaru',
  'Search project name or canvas size': 'Cari nama proyek atau ukuran kanvas',
  'Try another name or canvas size.': 'Coba nama atau ukuran kanvas lainnya.',
  'No matching projects': 'Tidak ada proyek yang cocok',
  'Projects unavailable': 'Proyek tidak tersedia',
  'OPEN PROJECT': 'BUKA PROYEK',
  'PROJECTS': 'PROYEK',
  'TRACKS': 'JALUR',
  'CLIPS': 'KLIP',
  'Manage your creative work': 'Kelola karya kreatif Anda',
  'Continue an existing edit': 'Lanjutkan pengeditan sebelumnya',

  // Project setup.
  'Set up your canvas before the edit begins.':
      'Atur kanvas sebelum mulai mengedit.',
  'PROJECT NAME': 'NAMA PROYEK',
  'Name your next edit': 'Beri nama untuk proyek Anda',
  'CANVAS RESOLUTION': 'RESOLUSI KANVAS',
  'FRAME RATE': 'LAJU FRAME',
  'Full HD · Landscape · 16:9': 'Full HD · Lanskap · 16:9',
  'Full HD · Portrait · 9:16': 'Full HD · Potret · 9:16',
  'HD · Landscape · 16:9': 'HD · Lanskap · 16:9',
  '4K · Landscape · 16:9': '4K · Lanskap · 16:9',
  'Square · 1:1': 'Persegi · 1:1',
  'Cancel': 'Batal',
  'Create': 'Buat',
  'Project name': 'Nama proyek',
  'Give your next idea a name': 'Beri nama untuk ide berikutnya',
  'Proyek Tanpa Nama': 'Proyek Tanpa Nama',

  // Main editor and transport.
  'Undo': 'Urungkan',
  'Redo': 'Ulangi',
  'Export': 'Ekspor',
  'More editor actions': 'Aksi editor lainnya',
  'Go to start': 'Ke awal',
  'Go to end': 'Ke akhir',
  'Play': 'Putar',
  'Pause playback': 'Jeda pemutaran',
  'Playback pending decoder validation': 'Pemutaran menunggu kesiapan dekoder',
  'Playback diagnostics': 'Diagnostik pemutaran',
  'Persistent Preview playback test': 'Uji pemutaran pratinjau persisten',
  'Measure persistent MediaCodec frame output':
      'Ukur keluaran frame MediaCodec persisten',
  'Save project': 'Simpan proyek',
  'Save the current editing session': 'Simpan sesi pengeditan saat ini',
  'Save': 'Simpan',
  'Open project': 'Buka proyek',
  'New project': 'Proyek baru',
  'Media library': 'Pustaka media',
  'Browse imported videos, photos and audio':
      'Telusuri video, foto, dan audio yang diimpor',
  'Close media library': 'Tutup pustaka media',
  'No media yet. Import a video, image, or audio file.':
      'Belum ada media. Impor video, gambar, atau audio.',
  'Preparing preview': 'Menyiapkan pratinjau',
  'Source file missing': 'File sumber tidak ditemukan',
  'Source video pada clip ini tidak tersedia.':
      'Video sumber untuk klip ini tidak tersedia.',
  'PROJECT SPACE': 'RUANG PROYEK',
  'MEDIA LIBRARY': 'PUSTAKA MEDIA',
  'MAIN VIDEO': 'VIDEO UTAMA',
  'Overlay video': 'Video overlay',
  'Visual Stack is independent from Timeline Group Lane.':
      'Urutan visual terpisah dari kelompok jalur linimasa.',
  'Timeline': 'Linimasa',
  'Add track': 'Tambah jalur',
  'Add video track': 'Tambah jalur video',
  'Add audio track': 'Tambah jalur audio',
  'Add text track': 'Tambah jalur teks',
  'Add shape track': 'Tambah jalur bentuk',
  'Add adjustment track': 'Tambah jalur penyesuaian',
  'No tracks yet. Use + to add a track.':
      'Belum ada jalur. Gunakan + untuk menambah jalur.',
  'Hide track headers': 'Sembunyikan header jalur',
  'Show track headers': 'Tampilkan header jalur',
  'Add to timeline': 'Tambahkan ke linimasa',
  'Add video': 'Tambah video',
  'Add audio': 'Tambah audio',
  'Add text': 'Tambah teks',
  'Add caption': 'Tambah takarir',
  'Add shape': 'Tambah bentuk',
  'Add effect': 'Tambah efek',
  'Add filter': 'Tambah filter',
  'Add overlay': 'Tambah overlay',
  'Import video': 'Impor video',
  'Close': 'Tutup',
  'Close project menu': 'Tutup menu proyek',
  'Close preview tools': 'Tutup alat pratinjau',
  'Open preview tools': 'Buka alat pratinjau',
  'PREVIEW TOOLS': 'ALAT PRATINJAU',
  'Pan canvas': 'Geser kanvas',
  'Lock canvas': 'Kunci kanvas',
  'Reset Preview view': 'Atur ulang tampilan pratinjau',
  'Zoom preview in': 'Perbesar pratinjau',
  'Zoom preview out': 'Perkecil pratinjau',
  'Zoom timeline in': 'Perbesar linimasa',
  'Zoom timeline out': 'Perkecil linimasa',
  'Show 3×3 grid': 'Tampilkan kisi 3×3',
  'Hide 3×3 grid': 'Sembunyikan kisi 3×3',
  'Show center guides': 'Tampilkan panduan tengah',
  'Hide center guides': 'Sembunyikan panduan tengah',
  'Show safe area': 'Tampilkan area aman',
  'Hide safe area': 'Sembunyikan area aman',
  'Main video': 'Video utama',
  'Swipe to scroll • Long-press clip to move • Drag edges to trim':
      'Geser untuk menggulir • Tekan klip lama untuk memindahkan • Seret tepi untuk memangkas',

  // Timeline and contextual tools.
  'Edit': 'Edit',
  'Audio': 'Audio',
  'Text': 'Teks',
  'Shape': 'Bentuk',
  'Effects': 'Efek',
  'Effect': 'Efek',
  'Captions': 'Takarir',
  'Caption': 'Takarir',
  'Adjustment': 'Penyesuaian',
  'Background': 'Latar',
  'Image': 'Gambar',
  'Video': 'Video',
  'Alignment': 'Perataan',
  'Geometry': 'Geometri',
  'Bold': 'Tebal',
  'Italic': 'Miring',
  'Regular': 'Reguler',
  'Condensed': 'Rapat',
  'Cursive': 'Kursif',
  'Mono': 'Monospace',
  'Font size': 'Ukuran font',
  'Text color': 'Warna teks',
  'Letter spacing': 'Jarak huruf',
  'Fill color': 'Warna isi',
  'Stroke width': 'Ketebalan garis',
  'Corner radius': 'Radius sudut',
  'Weight': 'Ketebalan',
  'OBJECT TRANSFORM': 'TRANSFORMASI OBJEK',
  'TEXT STYLE': 'GAYA TEKS',
  'SHAPE STYLE': 'GAYA BENTUK',
  'AUDIO TRACK': 'JALUR AUDIO',
  'EFFECT PRESETS': 'PRESET EFEK',
  'FILTER PRESETS': 'PRESET FILTER',
  'CLIP INSPECTOR': 'INSPEKTOR KLIP',
  'VIDEO TRANSITIONS': 'TRANSISI VIDEO',
  'SPEED CONTROLS': 'PENGATURAN KECEPATAN',
  'TRIM START': 'PANGKAS AWAL',
  'TRIM END': 'PANGKAS AKHIR',
  'FREE MOVE': 'GERAK BEBAS',
  'Layer & visibility': 'Lapisan & visibilitas',
  'Layer order': 'Urutan lapisan',
  'Transform': 'Transformasi',
  'Transform mode active': 'Mode transformasi aktif',
  'Clip settings': 'Pengaturan klip',
  'Text style': 'Gaya teks',
  'Caption style': 'Gaya takarir',
  'Shape style': 'Gaya bentuk',
  'Effect presets': 'Preset efek',
  'Filter presets': 'Preset filter',
  'Clip Preset Library': 'Pustaka Preset Klip',
  'Content Bundle Manager': 'Pengelola Paket Konten',
  'Install offline effects, animations, transitions, text and shapes':
      'Pasang efek, animasi, transisi, teks, dan bentuk secara luring',
  'Save, favorite and reuse clip attributes':
      'Simpan, favoritkan, dan gunakan kembali atribut klip',
  'Copy Attributes': 'Salin Atribut',
  'Paste Attributes': 'Terapkan Atribut',
  'Attributes copied.': 'Atribut berhasil disalin.',
  'Clipboard atribut masih kosong.': 'Papan klip atribut masih kosong.',
  'Apply copied style to compatible selected clips':
      'Terapkan gaya yang disalin ke klip terpilih yang kompatibel',
  'Select multiple timeline clips': 'Pilih beberapa klip di linimasa',
  'Turn off multi-selection': 'Matikan pilihan banyak klip',
  'Multi-selection': 'Pilihan banyak klip',
  'Multi-selection aktif. Tap klip untuk memilih beberapa.':
      'Pilihan banyak klip aktif. Ketuk klip untuk memilih beberapa.',
  'Multi-selection nonaktif.': 'Pilihan banyak klip nonaktif.',
  'Duplicate': 'Gandakan',
  'Duplicate Selected Clips': 'Gandakan Klip Terpilih',
  'Duplicate into free space in each lane':
      'Gandakan ke ruang kosong pada setiap jalur',
  'Delete': 'Hapus',
  'Delete clip': 'Hapus klip',
  'Delete Track': 'Hapus Jalur',
  'Delete track?': 'Hapus jalur?',
  'Delete track': 'Hapus jalur',
  'Delete selected track and its clips': 'Hapus jalur terpilih beserta klipnya',
  'Delete Selected Clips': 'Hapus Klip Terpilih',
  'Batch delete all unlocked selected clips':
      'Hapus semua klip terpilih yang tidak terkunci',
  'Split': 'Pisahkan',
  'Split clip': 'Pisahkan klip',
  'Transitions': 'Transisi',
  'Transitions are stored independently from clip animations.':
      'Transisi disimpan terpisah dari animasi klip.',
  'Between adjacent main-video clips':
      'Di antara klip video utama yang bersebelahan',
  'Place two main-video clips back-to-back, then select one to add a transition.':
      'Letakkan dua klip video utama secara berurutan, lalu pilih salah satunya untuk menambahkan transisi.',
  'Import a main video clip before adding transitions.':
      'Impor klip video utama sebelum menambahkan transisi.',
  'Dissolve': 'Larut',
  'Fade through black': 'Pudar melalui hitam',
  'Wipe': 'Sapuan',
  'Speed': 'Kecepatan',
  'Speed preview': 'Pratinjau kecepatan',
  'Slow Motion': 'Gerak lambat',
  'Speed Curve': 'Kurva kecepatan',
  'Curve editor preview': 'Pratinjau editor kurva',

  // Effects, filters and generated shapes.
  'Rounded rectangle': 'Persegi panjang membulat',
  'Rectangle': 'Persegi panjang',
  'Ellipse': 'Elips',
  'Brightness': 'Kecerahan',
  'Contrast': 'Kontras',
  'Cool': 'Dingin',
  'Warm': 'Hangat',
  'Fade': 'Pudar',
  'Soft blur': 'Buram lembut',
  'Gentle gaussian blur': 'Buram Gaussian lembut',
  'Grayscale treatment': 'Efek skala abu-abu',
  'Cool colour temperature': 'Temperatur warna dingin',
  'Warm colour temperature': 'Temperatur warna hangat',
  'Higher contrast': 'Kontras lebih tinggi',
  'Lift or lower exposure': 'Naikkan atau turunkan eksposur',
  'Reduce visual opacity': 'Kurangi opasitas visual',
  'Select a preset to apply it to this clip or adjustment layer.':
      'Pilih preset untuk diterapkan ke klip atau lapisan penyesuaian ini.',
  'Graphs are stored in this project; adjustment-layer graphs affect the composited Preview.':
      'Grafik efek disimpan dalam proyek ini; grafik pada lapisan penyesuaian memengaruhi komposisi pratinjau.',

  // Keyframe and editing feedback.
  'Add / update keyframe': 'Tambah / perbarui keyframe',
  'Remove at playhead': 'Hapus pada playhead',
  'Keyframe transform sudah tersimpan di frame ini.':
      'Keyframe transform sudah tersimpan pada frame ini.',
  'Tidak ada keyframe pada playhead saat ini.':
      'Tidak ada keyframe pada playhead saat ini.',
  'Playhead harus berada di dalam klip untuk membuat keyframe.':
      'Playhead harus berada di dalam klip untuk membuat keyframe.',
  'ANIMATION • TRANSFORM KEYFRAMES': 'ANIMASI • KEYFRAME TRANSFORMASI',
  'Pilih klip terlebih dahulu.': 'Pilih klip terlebih dahulu.',
  'Pilih klip terlebih dahulu untuk membuka preset.':
      'Pilih klip terlebih dahulu untuk membuka preset.',
  'Pilih klip tujuan terlebih dahulu.': 'Pilih klip tujuan terlebih dahulu.',
  'Pilih klip untuk menyalin atribut.': 'Pilih klip untuk menyalin atribut.',
  'Pilih klip visual terlebih dahulu.': 'Pilih klip visual terlebih dahulu.',
  'Pilih klip yang ingin diduplikasi.': 'Pilih klip yang ingin digandakan.',
  'Pilih text clip terlebih dahulu.': 'Pilih klip teks terlebih dahulu.',
  'Pilih track atau clip terlebih dahulu.':
      'Pilih jalur atau klip terlebih dahulu.',
  'Belum ada klip yang dipilih.': 'Belum ada klip yang dipilih.',
  'Belum ada project tersimpan.': 'Belum ada proyek tersimpan.',
  'Geser playhead ke dalam area klip untuk melakukan split.':
      'Geser playhead ke dalam area klip untuk memisahkan.',
  'Media ditambahkan ke timeline.': 'Media berhasil ditambahkan ke linimasa.',
  'Media tersebut sudah ada di library project.':
      'Media tersebut sudah ada di pustaka proyek.',
  'Media tidak dapat ditambahkan ke timeline.':
      'Media tidak dapat ditambahkan ke linimasa.',
  'Tidak ada klip kompatibel.': 'Tidak ada klip yang kompatibel.',
  'Tidak ada ruang kosong untuk duplikasi.':
      'Tidak ada ruang kosong untuk menggandakan klip.',
  'A transition already exists at this cut.':
      'Transisi sudah tersedia pada titik potong ini.',
  'Export video belum tersedia; pipeline masuk Phase 7.':
      'Ekspor video belum tersedia; pipeline masuk Fase 7.',
  'Import a video before opening playback diagnostics.':
      'Impor video sebelum membuka diagnostik pemutaran.',
  'Rename track': 'Ubah nama jalur',
  'Track name': 'Nama jalur',
  'Hide Track': 'Sembunyikan jalur',
  'Show Track': 'Tampilkan jalur',
  'Hide Clip': 'Sembunyikan klip',
  'Show Clip': 'Tampilkan klip',
  'Lock Track': 'Kunci jalur',
  'Unlock Track': 'Buka kunci jalur',
  'Lock Clip': 'Kunci klip',
  'Unlock Clip': 'Buka kunci klip',
  'Bring to Front': 'Pindahkan ke paling depan',
  'Send to Back': 'Pindahkan ke paling belakang',
  'Move Forward': 'Majukan satu lapisan',
  'Move Backward': 'Mundurkan satu lapisan',
  'Drag outward or inward to resize • Move around the center to rotate':
      'Seret ke luar atau ke dalam untuk mengubah ukuran • Gerakkan mengitari titik tengah untuk memutar',
  'Increase opacity': 'Tambah opasitas',
  'Reduce opacity': 'Kurangi opasitas',
  'Scale +': 'Skala +',
  'Scale −': 'Skala −',
  'Rotate +15°': 'Putar +15°',
  'Rotate −15°': 'Putar −15°',
  'Extend 0.5s': 'Perpanjang 0,5 dtk',
  'Trim 0.5s': 'Pangkas 0,5 dtk',
  'Changes are saved automatically.': 'Perubahan disimpan otomatis.',
  'Persistent Preview test gagal: ': 'Uji pratinjau persisten gagal: ',
  'Persistent seek failed: ': 'Pencarian persisten gagal: ',
  'Close diagnostics': 'Tutup diagnostik',
  'Decode failed': 'Dekode gagal',
  'Decoded frame preview': 'Pratinjau frame hasil dekode',
  'Decoding sequential frames': 'Mendekode frame secara berurutan',
  'Frame image could not be presented': 'Gambar frame tidak dapat ditampilkan',
  'Observed FPS': 'FPS teramati',
  'Open failed': 'Gagal membuka',
  'Opening MediaCodec session…': 'Membuka sesi MediaCodec…',
  'Output PTS': 'PTS keluaran',
  'PERSISTENT DECODER DIAGNOSTICS': 'DIAGNOSTIK DEKODER PERSISTEN',
  'Pull latency': 'Latensi pengambilan',
  'Receiving frames': 'Menerima frame',
  'Seek +1 second in same session': 'Geser +1 detik dalam sesi yang sama',
  'Seek failed': 'Pencarian gagal',
  'Session close failed': 'Gagal menutup sesi',
  'Start test': 'Mulai uji',
  'Stop / release': 'Hentikan / lepaskan',
  'Stopped; session released': 'Dihentikan; sesi dilepas',
  'Video source': 'Sumber video',
  'Belum ada video terimpor untuk diuji.':
      'Belum ada video yang diimpor untuk diuji.',
  'Tutup inspector': 'Tutup inspector',
};

class Text extends material.StatelessWidget {
  const Text(
    this.data, {
    material.Key? key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaleFactor,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
    this.translate = true,
  })  : _textKey = key,
        super(key: null);

  final material.Key? _textKey;
  final String data;
  final material.TextStyle? style;
  final material.StrutStyle? strutStyle;
  final material.TextAlign? textAlign;
  final material.TextDirection? textDirection;
  final material.Locale? locale;
  final bool? softWrap;
  final material.TextOverflow? overflow;
  final double? textScaleFactor;
  final material.TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final material.TextWidthBasis? textWidthBasis;
  final material.TextHeightBehavior? textHeightBehavior;
  final material.Color? selectionColor;
  final bool translate;

  @override
  material.Widget build(material.BuildContext context) {
    return material.Text(
      translate ? translateUiText(data) : data,
      key: _textKey,
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaleFactor: textScaleFactor,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: semanticsLabel,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionColor: selectionColor,
    );
  }
}
