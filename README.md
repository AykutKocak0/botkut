# Botkut

Botkut, C++17 ile yazılmış, UCI protokolünü konuşan bir satranç motorudur. Yanında motora karşı oynamak için Godot ile yazılmış bir görselleştirici (GUI) gelir.

## Özellikler

**Tahta ve hamle üretimi**
- Bitboard tabanlı tahta gösterimi
- Kaleler ve filler için magic bitboard'lar
- Zobrist hash (tahta ve ayrı piyon anahtarı)
- Perft ile doğrulanmış hamle üretimi (standart test pozisyonlarının hepsinde doğru sonuç verir)

**Arama**
- Iterative deepening ve aspiration window
- Principal Variation Search (PVS)
- Transposition table (varsayılan 64 MB, `setoption name Hash` ile değiştirilebilir)
- Null move pruning, reverse futility pruning, Late Move Pruning (LMP), Late Move Reductions (LMR), razoring, Internal Iterative Reduction
- Şah çekmede derinlik uzatma (check extension)
- Hamle sıralaması: hash hamlesi, SEE ile yakalamalar, killer hamleler, countermove, history ve continuation history
- Quiescence search (yakalamalar ve sessiz şahlar, SEE ile budama)
- Tekrar ve 50 hamle kuralı tespiti
- Kalan süre ve artışa göre zaman yönetimi

**Değerlendirme**
- NNUE: `(768 → 256)x2 → 1` perspektif ağı, SCReLU, int16 accumulator ve hamle başına artımlı güncelleme, AVX2. Ağ, motorun kendi kendine oynadığı oyunlarla [bullet](https://github.com/jw1912/bullet) kullanılarak eğitildi (aşağıya bakın).
- Ağ dosyası yoksa aşağıdaki el yazımı değerlendirme kullanılır:
- Oyun evresine göre geçişli (tapered) değerlendirme
- Taş-kare tabloları (PST)
- Piyon yapısı (çift, izole, geri kalmış, bağlı, geçer piyon) ve piyon hash tablosu
- Geçer piyonlarda şah uzaklığı, bloke/serbest yol ve "karenin kuralı" ile durdurulamayan piyon
- Materyal dengesizliği (piyon sayısına göre at/kale, iki hafif taş - kale), fil çifti
- Taş hareketliliği (mobility), ileri karakol (outpost), kalenin açık/yarı açık hatta ve 7. sırada olması
- Şah güvenliği: saldıran taş sayısı, güvenli şah tehditleri, piyon kalkanı ve piyon fırtınası
- Tehditler, açmazdaki taşlar, sıkışmış taş kalıpları
- Oyun sonu ölçekleme (zıt renkli filler, piyonsuz küçük üstünlük), mop-up değerlendirmesi ve bilinen berabere materyal tespiti

## Klasör Yapısı

```
Chess-Engine-Project/
├── Chess Engine/              # C++ motor kaynak kodu
│   ├── main.cpp               # UCI döngüsü
│   ├── Board.*                # Tahta, make/unmake, FEN, SEE
│   ├── GenerateMoves.*        # Hamle üretimi, saldırı tabloları
│   ├── Search.*               # Arama
│   ├── EngineEval.*           # Değerlendirme
│   ├── EvalParams.*           # Değerlendirme ağırlıkları (tuning için tek yerde)
│   ├── TranspositionTable.*   # Hash tabloları
│   ├── TimeManagement.*       # Zaman yönetimi
│   ├── Constants.*            # Zobrist anahtarları, maskeler, LMR tablosu
│   ├── Magics.h               # Hazır magic sayıları
│   ├── MagicCreator.c         # Magic sayılarını üreten ayrı araç (motora derlenmez)
│   └── CMakeLists.txt
└── Chess Engine Visualizer/   # Godot 4.6 görselleştirici projesi
```

## Derleme

Herhangi bir modern C++17 derleyicisi (GCC, Clang veya MSVC) yeterlidir. Komutları `Chess Engine` klasörünün içinde çalıştırın.

### GCC / MinGW

```bash
cd "Chess Engine"
g++ -O3 -std=c++17 -mavx2 *.cpp -o Botkut
```

NNUE hesabı AVX2 ile hızlandırılır (`-mavx2`, MSVC'de `/arch:AVX2`). Bu bayrak verilmezse aynı sonucu veren daha yavaş bir yol kullanılır.

Windows'ta MinGW ile derlerseniz, exe'nin MinGW DLL'leri olmadan da çalışması için `-static` eklemeniz önerilir:

```bash
g++ -O3 -std=c++17 -mavx2 -static *.cpp -o Botkut.exe
```

### CMake

```bash
cd "Chess Engine"
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release
```

## Kullanım

### Görselleştirici ile oynamak

1. Motoru derleyin.
2. Oluşan `Botkut.exe` dosyasını `Chess Engine Visualizer` klasörüne kopyalayın. Görselleştirici motoru önce kendi exe'sinin yanında, sonra proje klasöründe (`res://Botkut.exe`) arar.
3. `Chess Engine Visualizer` klasörünü Godot 4.6 ile açıp projeyi çalıştırın.

Görselleştiricide şunlar var:
- İnsan vs Bot ve İnsan vs İnsan modları
- Maksimum arama derinliği ayarı
- Tahtayı çevirme (siyahla oynama)
- FEN ile pozisyon yükleme
- Piyon terfisinde taş seçimi
- Değerlendirme göstergesi

> Not: Görselleştirici şu an yalnızca Windows'ta çalışır, çünkü motoru `Botkut.exe` adıyla arar.

### UCI arayüzü olarak

Botkut standart girdi/çıktı üzerinden UCI konuştuğu için Cute Chess, Arena, BanksiaGUI gibi UCI destekli arayüzlere motor olarak eklenebilir.

Desteklenen komutlar:

| Komut | Açıklama |
|---|---|
| `uci`, `isready`, `ucinewgame`, `quit` | Standart UCI komutları |
| `setoption name Hash value N` | Hash tablosu boyutunu N MB yapar (1-4096, varsayılan 64) |
| `setoption name Clear Hash` | Hash tablolarını temizler |
| `setoption name UseNNUE value true\|false` | NNUE'yi açar/kapatır (kapalıyken el yazımı değerlendirme kullanılır) |
| `setoption name EvalFile value <dosya>` | Başka bir ağ dosyası yükler |
| `position startpos [moves ...]` | Başlangıç pozisyonunu kurar |
| `position fen <FEN> [moves ...]` | FEN'den pozisyon kurar |
| `go depth N` | Belirtilen derinliğe kadar arar |
| `go wtime/btime/winc/binc/movestogo` | Süreye göre arar |
| `go movetime N` | Hamle başına sabit N ms arar |
| `go nodes N` | N düğüm aradıktan sonra durur |
| `go infinite` | `stop` gelene kadar arar |
| `stop` | Aramayı durdurur, motor `bestmove` ile cevap verir |
| `perft N` | N derinliğinde perft çalıştırır, düğüm sayısını ve hızı yazar |
| `perftcheck` | 6 standart pozisyonda perft çalıştırır, bilinen sonuçlarla karşılaştırır |
| `nnuecheck [derinlik]` | Perft pozisyonlarındaki her düğümde artımlı güncellenen NNUE accumulator'ını sıfırdan hesaplananla karşılaştırır |
| `bench [derinlik]` | 10 sabit pozisyonu sabit derinlikte (varsayılan 10) arar, toplam düğüm sayısını yazar |
| `eval` | Mevcut pozisyonun el yazımı değerlendirmesini iki taraf için, ağ yüklüyse NNUE değerlendirmesini de yazar |
| `checklegal <hamle>` | Hamlenin legal olup olmadığını yazar (görselleştirici kullanır) |
| `fen` | Mevcut pozisyonun FEN'ini yazar |
| `datagen <oyun> <düğüm> <dosya> [tohum] [oyun başına pozisyon] [epd\|bullet]` | Kendi kendine oynayıp tuning ya da NNUE verisi üretir (aşağıya bakın) |

### Veri üretimi (datagen)

Motor kendi kendine oynar ve oyunlardaki sakin pozisyonları oyun sonucuyla birlikte EPD olarak yazar. Her satır şöyle görünür:

```
<pozisyon> c9 "1-0"; ce 35;
```

`c9` beyaz açısından oyun sonucu, `ce` sıradaki taraf açısından arama skorudur. Her oyun 8-9 rastgele hamleyle başlar; böylece oyunlar birbirinden farklı olur. Komut satırından da çalıştırılabilir. Birden fazla çekirdek kullanmak için her süreçte farklı bir tohum ve dosya verin:

```bash
Botkut.exe datagen 10000 5000 data_1.epd 1
Botkut.exe datagen 10000 5000 data_2.epd 2
```

NNUE eğitimi için son argüman `bullet` verilir. Satırlar bu durumda [bullet](https://github.com/jw1912/bullet) eğiticisinin metin formatında yazılır. Skor ve sonuç beyaz açısındandır:

```
<tam FEN> | 35 | 1.0
```

Oyun başına pozisyon sayısı `0` verilirse her oyundaki bütün sakin pozisyonlar yazılır:

```bash
Botkut.exe datagen 20000 5000 nnue_1.txt 1 0 bullet
```

### NNUE ağı

Ağ dosyası bu depoda yer almaz. Motor ağı şu sırayla arar; `uci` cevabındaki `info string evaluation: ...` satırı hangisinin kullanıldığını söyler:

1. Exe'ye gömülmüş ağ. Derlemeden önce `python embed_net.py <ağ.nnue>` çalıştırılırsa ağ `botkut_net.inc` dosyasına yazılır ve derlemeyle exe'nin içine girer. Böylece exe tek başına taşınabilir. Ağ değişince bu komut tekrar çalıştırılıp yeniden derlenir.
2. Gömülü ağ yoksa exe'nin bulunduğu klasörde, sonra çalışma klasöründe `botkut.nnue`.
3. Hiçbiri yoksa el yazımı değerlendirme.

`setoption name EvalFile` her durumda başka bir ağ yükler; dosya açılamazsa kullanılan ağ değişmez.

Dosya, bullet'ın `quantised.bin` çıktısıdır: `768 x 256` girdi ağırlığı, 256 girdi biası, `2 x 256` çıktı ağırlığı ve 1 çıktı biası, hepsi int16 (QA = 255, QB = 64), 64 bayta tamamlanmış. Çıktı `* 400 / (QA * QB)` ile sıradaki tarafın açısından centipawn'a çevrilir.

Eğitim verisi `datagen ... 0 bullet` ile üretilir; `bullet-utils convert --from text`, `interleave` ve `shuffle` ile bullet'ın ikili formatına çevrilir.

### Texel tuning

Datagen'in ürettiği dosyalarla `EvalParams` içindeki ağırlıklar ayarlanabilir. Tuner her ağırlığı ±1 değiştirip oyun sonuçlarıyla tahmin arasındaki ortalama kare hatayı düşürüyorsa değişikliği tutar:

```bash
Botkut.exe tune threads=8 data_1.epd data_2.epd data_3.epd
```

Seçenekler: `threads=N`, `max=N` (rastgele N pozisyon kullan), `iters=N`, `lambda=X` (1 = yalnızca oyun sonucu, 0 = yalnızca datagen arama skoru), `valid=X` (doğrulama payı, varsayılan 0.1), `patience=N` (varsayılan 3), `out=İSİM`. Piyonun materyal değeri sabit tutulur (diğer değerler ona göre ölçeklenir); şah güvenliği tablosunun nadiren ulaşılan üst kısmı (55 ve sonrası) da ayarlanmaz.

Her dosyanın son %10'u (yani bütün oyunlar) tuning'e katılmaz, yalnızca doğrulama hatasını ölçmek için kullanılır. Eğitim hatası düşerken doğrulama hatası düşmüyorsa ağırlıklar veriyi ezberlemeye başlamıştır; doğrulama hatası `patience` iterasyon boyunca yeni bir en iyi değere ulaşmazsa tuning durur.

Çıktı dosyaları:

| Dosya | İçerik |
|---|---|
| `tuned.txt`, `tuned_EvalParams.txt` | Güncel ağırlıklar, her 50 ağırlıkta bir kaydedilir |
| `tuned_iterN.txt` | N. iterasyon sonundaki ağırlıklar |
| `tuned_best.txt`, `tuned_best_EvalParams.txt` | Doğrulama hatası en düşük olan ağırlıklar (kullanılması önerilen) |

`.txt` dosyaları `params` ile yüklenebilir; `_EvalParams.txt` dosyaları `EvalParams.h`'ye yapıştırılabilir C++ kodudur.

Ayarlanmış değerlerle motoru yeniden derlemeden çalıştırmak veya tuning'e kaldığı yerden devam etmek için:

```bash
Botkut.exe params tuned_best.txt
Botkut.exe params tuned.txt tune threads=8 data_1.epd data_2.epd data_3.epd
```

Örnek:

```
position startpos moves e2e4 e7e5
go depth 10
```

## Bilinen Sınırlamalar

- `setoption` yalnızca `Hash` ve `Clear Hash` seçeneklerini tanır; `Threads` ve ponder desteklenmiyor.
- PV, transposition table'dan sonuç alınan düğümlerde kısa kalabilir.

## Doğrulama

Hamle üretimini 6 standart perft pozisyonuyla kontrol etmek için:

```bash
Botkut.exe perftcheck
```

Her satır `PASS` olmalı ve son satır `perft: all passed` demeli. Bir hata varsa program 1 koduyla çıkar.

Arama ya da değerlendirme değişikliklerinden sonra:

```bash
Botkut.exe bench
```

Bench sonucu ağa bağlıdır: ağ yokken (ya da `UseNNUE false` iken) el yazımı değerlendirmenin, ağ varken o ağın imzası çıkar.

Bench her pozisyonu temiz tablolarla tek thread'de aradığı için toplam düğüm sayısı her çalıştırmada ve her makinede aynıdır. Bu sayı yalnızca arama ya da değerlendirme davranışı değiştiğinde değişir. Sadece kodu düzenleyen (refactor) bir değişiklikten sonra farklı çıkıyorsa, davranış istemeden değişmiş demektir.
