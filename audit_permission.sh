#!/bin/bash
# ==============================================================================
# DERS        : İşletim Sistemleri
# PROJE       : 7. İşletim Sistemi Güvenliği - Kullanıcı Hakları Yönetimi
# AMAÇ        : Linux dosya/dizin izinlerini ve kullanıcı yetkilerini denetlemek,
#               eksik veya hatalı izinleri tespit edip otomatik düzenlemek.
# ARAÇLAR     : Bash, chmod, chown, chgrp, stat, test, find, useradd, groupadd,
#               usermod, runuser
#
# KULLANIM    : sudo bash "işletim sistemleri ödev.sh"
#               sudo bash "işletim sistemleri ödev.sh" --adim   (ekran görüntüsü modu:
#               her bölümden sonra durur, ekranı temizler, ENTER bekler)
#
# NOT         : Test ortamı /srv altında oluşturulur. Çünkü Ubuntu 22.04+ üzerinde
#               ev dizinleri varsayılan olarak 750'dir ve diğer kullanıcılar ev
#               dizininin içine giremez. Bu durumda erişim testlerinin hepsi, izin
#               politikasından bağımsız olarak "YOK" çıkardı. /srv herkesin
#               geçebildiği (755) bir dizin olduğu için testler doğru sonuç verir.
#               Rapor dosyası ise kullanıcının ev dizinindeki proje klasörüne yazılır.
# ==============================================================================

# ------------------------------------------------------------------------------
# TERMİNAL RENKLERİ
# ------------------------------------------------------------------------------
YESIL="\e[32m"; MAVI="\e[34m"; SARI="\e[33m"; KIRMIZI="\e[31m"
TURKUAZ="\e[36m"; KALIN="\e[1m"; SIFIRLA="\e[0m"

# ------------------------------------------------------------------------------
# 0. ÖN KONTROLLER (root yetkisi ve gerekli komutlar)
# ------------------------------------------------------------------------------
if [[ $EUID -ne 0 ]]; then
    echo -e "${KIRMIZI}[KRİTİK HATA] Kullanıcı oluşturma, chown ve erişim testleri için root yetkisi gereklidir.${SIFIRLA}"
    echo -e "${SARI}Doğru kullanım: sudo bash \"işletim sistemleri ödev.sh\"${SIFIRLA}"
    exit 1
fi

for KOMUT in stat chmod chown chgrp useradd groupadd usermod runuser find getent; do
    if ! command -v "$KOMUT" >/dev/null 2>&1; then
        echo -e "${KIRMIZI}[HATA] Gerekli komut bulunamadı: $KOMUT${SIFIRLA}"
        exit 1
    fi
done

# ------------------------------------------------------------------------------
# ORTAM DEĞİŞKENLERİ
# ------------------------------------------------------------------------------
ASIL_KULLANICI="${SUDO_USER:-}"
if [[ -z "$ASIL_KULLANICI" || "$ASIL_KULLANICI" == "root" ]]; then
    # sudo ile çalıştırılmadıysa ilk normal kullanıcıyı (UID >= 1000) bul
    ASIL_KULLANICI=$(getent passwd | awk -F: '$3>=1000 && $3<60000 {print $1; exit}')
fi
if [[ -z "$ASIL_KULLANICI" ]]; then
    echo -e "${KIRMIZI}[HATA] Normal bir kullanıcı bulunamadı.${SIFIRLA}"
    exit 1
fi

ASIL_EV_DIZINI=$(getent passwd "$ASIL_KULLANICI" | cut -d: -f6)
ASIL_GRUP=$(id -gn "$ASIL_KULLANICI")

PROJE_DIZINI="$ASIL_EV_DIZINI/işletim sistemleri ödev"          # Rapor burada tutulur
CALISMA_ALANI="/srv/işletim sistemleri ödev/guvenlik_ortami"    # Test ortamı burada kurulur
RAPOR_DOSYASI="$PROJE_DIZINI/işletim_sistemleri_ödev_raporu.txt"

# Ekran görüntüsü modu (--adim): her bölümde durup ENTER bekler
ADIM_MODU=0
for ARG in "$@"; do
    [[ "$ARG" == "--adim" ]] && ADIM_MODU=1
done
BASLIK_SAYACI=0

# Sayaçlar (özet raporu için)
DUZELTILEN_IZIN=0
UYGUN_IZIN=0
DUZELTILEN_SAHIP=0
UYGUN_SAHIP=0
TOPLAM_TEST=0
BASARILI_TEST=0
BASARISIZ_TEST=0
HAK_KONTROL=0
HAK_DUZELTILEN=0

mkdir -p "$PROJE_DIZINI"
chown "$ASIL_KULLANICI:$ASIL_GRUP" "$PROJE_DIZINI"

# ------------------------------------------------------------------------------
# YARDIMCI FONKSİYONLAR
# ------------------------------------------------------------------------------
# Hem terminale (renkli) hem rapor dosyasına (renksiz) yazar.
log_yaz() {
    local renk="$1"
    shift
    local mesaj="$*"
    printf '%b%b%b\n' "$renk" "$mesaj" "$SIFIRLA"
    printf '%b\n' "$mesaj" | sed 's/\x1b\[[0-9;]*m//g' >> "$RAPOR_DOSYASI"
}

# --adim modunda: kullanıcı ekran görüntüsünü alsın diye bekler ve ekranı temizler
ekran_bekle() {
    [[ $ADIM_MODU -eq 1 ]] || return 0
    printf '\n%b' "${SARI}${KALIN}>>> EKRAN GÖRÜNTÜSÜ ZAMANI: görüntüyü al, sonra devam için ENTER'a bas... ${SIFIRLA}"
    read -r _
    clear
}

baslik_yaz() {
    local cizgi="================================================================================"
    [[ $BASLIK_SAYACI -gt 0 ]] && ekran_bekle
    BASLIK_SAYACI=$((BASLIK_SAYACI + 1))
    log_yaz "" ""
    log_yaz "${MAVI}${KALIN}" "$cizgi"
    log_yaz "${MAVI}${KALIN}" "$1"
    log_yaz "${MAVI}${KALIN}" "$cizgi"
}

alt_baslik_yaz() {
    log_yaz "${TURKUAZ}${KALIN}" "\n--- $1 ---"
}

# Rapor dosyasını başlat
{
    echo "================================================================================"
    echo "İŞLETİM SİSTEMİ GÜVENLİĞİ: KULLANICI HAKLARI YÖNETİMİ - DENETİM VE İŞLEM RAPORU"
    echo "Çalıştıran Yönetici : $ASIL_KULLANICI"
    echo "Test Ortamı         : $CALISMA_ALANI"
    echo "İşletim Sistemi     : $(. /etc/os-release 2>/dev/null && echo "$PRETTY_NAME")"
    echo "Çekirdek            : $(uname -sr)"
    echo "Tarih / Saat        : $(date '+%Y-%m-%d %H:%M:%S')"
    echo "================================================================================"
} > "$RAPOR_DOSYASI"

# ==============================================================================
# YARDIMCI: Komutu başka bir kullanıcı kimliğiyle ÇALIŞTIR (birincil + ek gruplarıyla)
# Grup listesi 'id -G' ile alınıp setpriv --groups ile açıkça verilir.
# ==============================================================================
kullanici_olarak() {
    local k="$1"
    shift
    if command -v setpriv >/dev/null 2>&1; then
        setpriv --reuid="$k" --regid="$(id -g "$k")" --groups="$(id -G "$k" | tr ' ' ',')" -- "$@"
    else
        runuser -u "$k" -- "$@"
    fi
}

# ==============================================================================
# YARDIMCI: Kullanıcının hedefe TEK bir hakkı (r, w veya x) var mı?  (0 = evet)
# ÖNEMLİ: Ubuntu 25.10+ / 26.04 sistemlerinde varsayılan 'test' komutu Rust ile
# yazılmış uutils sürümüdür ve kullanıcının EK gruplarını (usermod -aG ile
# eklenenleri) hesaba katmaz. Bu yüzden test, bash'in yerleşik (builtin) 'test'
# komutuyla yapılır; bu komut erişimi doğrudan çekirdeğe sorar ve ek grupları sayar.
# ==============================================================================
erisim_var_mi() {
    local kullanici="$1" hedef="$2" hak="$3"
    kullanici_olarak "$kullanici" bash -c 'test "-$2" "$1"' _ "$hedef" "$hak" 2>/dev/null
}

# ==============================================================================
# FONKSİYON 1: KULLANICI ERİŞİM HAKKI TESTİ (r / w / x)
# Bir kullanıcının hedefe GERÇEK erişimini (runuser ile o kullanıcı olarak) test eder.
# 4. parametre (beklenen, örn. "rw-") verilirse sonucu karşılaştırıp DOĞRU/HATALI yazar.
# ==============================================================================
kullanici_erisim_kontrol() {
    local kullanici="$1"
    local hedef="$2"
    local etiket="$3"
    local beklenen="${4:-}"

    local r="-" w="-" x="-"
    erisim_var_mi "$kullanici" "$hedef" r && r="r"
    erisim_var_mi "$kullanici" "$hedef" w && w="w"
    erisim_var_mi "$kullanici" "$hedef" x && x="x"
    local gercek="${r}${w}${x}"

    local durum="" renk=""
    if [[ -n "$beklenen" ]]; then
        TOPLAM_TEST=$((TOPLAM_TEST + 1))
        if [[ "$gercek" == "$beklenen" ]]; then
            BASARILI_TEST=$((BASARILI_TEST + 1))
            durum="[DOGRU]  beklenen=$beklenen"
            renk="$YESIL"
        else
            BASARISIZ_TEST=$((BASARISIZ_TEST + 1))
            durum="[HATALI] beklenen=$beklenen"
            renk="$KIRMIZI"
        fi
    fi

    local satir
    printf -v satir "  %-15s -> %-30s | Erişim: %s %s" "$kullanici" "$etiket" "$gercek" "$durum"
    log_yaz "$renk" "$satir"
}

# ==============================================================================
# FONKSİYON 2: İZİN VE SAHİPLİK DENETİMİ + KOŞULLU DÜZENLEME (chmod & chown)
# Politikaya uymayan izin/sahiplik varsa düzeltir, uyuyorsa dokunmaz.
# ==============================================================================
izin_ve_sahiplik_denetle() {
    local hedef="$1"
    local hedef_izin="$2"
    local hedef_sahip="$3"
    local hedef_grup="$4"
    local aciklama="$5"

    if [[ ! -e "$hedef" ]]; then
        log_yaz "${KIRMIZI}" "[HATA] Hedef bulunamadı: $hedef"
        return 1
    fi

    local mevcut_izin mevcut_sahip mevcut_grup
    mevcut_izin=$(stat -c "%a" "$hedef")
    mevcut_sahip=$(stat -c "%U" "$hedef")
    mevcut_grup=$(stat -c "%G" "$hedef")

    log_yaz "${TURKUAZ}${KALIN}" "\n[DENETİM] Hedef: $(basename "$hedef") ($aciklama)"
    log_yaz "" "  Mevcut Durum   -> İzin: $mevcut_izin ($(stat -c '%A' "$hedef")) | Sahip: $mevcut_sahip:$mevcut_grup"
    log_yaz "" "  Hedef Politika -> İzin: $hedef_izin | Sahip: $hedef_sahip:$hedef_grup"

    # 1. Adım: İzin kontrolü (chmod)
    if [[ "$mevcut_izin" != "$hedef_izin" ]]; then
        log_yaz "${SARI}" "  [TESPİT] İzin uyuşmazlığı ($mevcut_izin != $hedef_izin). 'chmod $hedef_izin' uygulanıyor..."
        chmod "$hedef_izin" "$hedef"
        DUZELTILEN_IZIN=$((DUZELTILEN_IZIN + 1))
        log_yaz "${YESIL}" "  [GÜNCELLENDİ] Yeni izin: $(stat -c '%a (%A)' "$hedef")"
    else
        UYGUN_IZIN=$((UYGUN_IZIN + 1))
        log_yaz "${YESIL}" "  [UYGUN] İzinler politika ile uyumlu ($mevcut_izin). Değişiklik yapılmadı."
    fi

    # 2. Adım: Sahiplik kontrolü (chown)
    if [[ "$mevcut_sahip" != "$hedef_sahip" || "$mevcut_grup" != "$hedef_grup" ]]; then
        log_yaz "${SARI}" "  [TESPİT] Sahiplik uyuşmazlığı ($mevcut_sahip:$mevcut_grup != $hedef_sahip:$hedef_grup). 'chown' uygulanıyor..."
        chown "$hedef_sahip:$hedef_grup" "$hedef"
        DUZELTILEN_SAHIP=$((DUZELTILEN_SAHIP + 1))
        log_yaz "${YESIL}" "  [GÜNCELLENDİ] Yeni sahip/grup: $(stat -c '%U:%G' "$hedef")"
    else
        UYGUN_SAHIP=$((UYGUN_SAHIP + 1))
        log_yaz "${YESIL}" "  [UYGUN] Sahip ve grup doğru ($mevcut_sahip:$mevcut_grup)."
    fi
}

# ==============================================================================
# FONKSİYON 3: GÜVENLİK TARAMASI (herkese yazılabilir dosya/dizin + SUID/SGID)
# ==============================================================================
guvenlik_taramasi() {
    local etiket="$1"
    local acik_yazilabilir suid_sgid

    acik_yazilabilir=$(find "$CALISMA_ALANI" ! -type l -perm -0002 2>/dev/null)
    suid_sgid=$(find "$CALISMA_ALANI" -type f \( -perm -4000 -o -perm -2000 \) 2>/dev/null)

    log_yaz "${TURKUAZ}" "[TARAMA - $etiket]"
    if [[ -n "$acik_yazilabilir" ]]; then
        local adet
        adet=$(echo "$acik_yazilabilir" | wc -l)
        log_yaz "${KIRMIZI}" "  Herkesin yazabildiği (o+w) $adet öğe bulundu:"
        while IFS= read -r satir; do
            log_yaz "" "    - $(basename "$satir") [$(stat -c '%a' "$satir")]"
        done <<< "$acik_yazilabilir"
    else
        log_yaz "${YESIL}" "  Herkesin yazabildiği (o+w) dosya/dizin bulunmadı."
    fi

    if [[ -n "$suid_sgid" ]]; then
        log_yaz "${SARI}" "  SUID/SGID bitli dosyalar bulundu:"
        while IFS= read -r satir; do
            log_yaz "" "    - $(basename "$satir") [$(stat -c '%a' "$satir")]"
        done <<< "$suid_sgid"
    else
        log_yaz "${YESIL}" "  SUID/SGID bitli dosya bulunmadı."
    fi
}


# ==============================================================================
# FONKSİYON 4: KULLANICI BELİRLİ HAKLARA (r/w/x) SAHİP Mİ?  (0 = evet, 1 = hayır)
# Örnek: hak_var_mi sistem_uzmani /yol/dosya rw
# ==============================================================================
hak_var_mi() {
    local kullanici="$1" hedef="$2" haklar="$3" i
    for ((i = 0; i < ${#haklar}; i++)); do
        erisim_var_mi "$kullanici" "$hedef" "${haklar:i:1}" || return 1
    done
    return 0
}

# ==============================================================================
# BÖLÜM 1: KULLANICI VE GRUP YÖNETİMİ (ROL TABANLI YETKİ YAPISI)
# ==============================================================================
baslik_yaz "BÖLÜM 1: Sistem Kullanıcıları ve Güvenlik Gruplarının Yapılandırılması"

log_yaz "" "Rol yapısı:"
log_yaz "" "  sistem_uzmani   -> sistem_yoneticileri grubu (yetkili yönetici)"
log_yaz "" "  yazilimci_user  -> yazilim_ekibi grubu       (geliştirici)"
log_yaz "" "  denetci_user    -> özel grubu yok            (standart dış kullanıcı = 'other')"
log_yaz "" ""

for GRUP in sistem_yoneticileri yazilim_ekibi; do
    if ! getent group "$GRUP" >/dev/null; then
        groupadd "$GRUP"
        log_yaz "${YESIL}" "[GRUP OLUŞTURULDU] $GRUP"
    else
        log_yaz "${TURKUAZ}" "[GRUP MEVCUT] $GRUP"
    fi
done

kullanici_olustur() {
    local ad="$1"
    local grup="$2"
    if id -u "$ad" >/dev/null 2>&1; then
        log_yaz "${TURKUAZ}" "[KULLANICI MEVCUT] $ad"
    else
        if [[ -n "$grup" ]]; then
            useradd -M -s /usr/sbin/nologin -g "$grup" "$ad"
        else
            useradd -M -s /usr/sbin/nologin "$ad"
        fi
        log_yaz "${YESIL}" "[KULLANICI OLUŞTURULDU] $ad"
    fi
}

kullanici_olustur "sistem_uzmani"  "sistem_yoneticileri"
kullanici_olustur "yazilimci_user" "yazilim_ekibi"
kullanici_olustur "denetci_user"   ""

# Asıl kullanıcıyı yönetici grubuna ekle
usermod -aG sistem_yoneticileri "$ASIL_KULLANICI"
log_yaz "${YESIL}" "[GRUP ÜYELİĞİ] $ASIL_KULLANICI -> sistem_yoneticileri grubuna eklendi."

log_yaz "" "\nTanımlanan Kullanıcıların Kimlik Bilgileri (id):"
for KULL in "$ASIL_KULLANICI" sistem_uzmani yazilimci_user denetci_user; do
    log_yaz "" "  -> $(id "$KULL")"
done

# ==============================================================================
# BÖLÜM 2: TEST ORTAMININ OLUŞTURULMASI VE İLK ERİŞİM DENETİMİ (ÖNCE)
# ==============================================================================
baslik_yaz "BÖLÜM 2: Korunacak Dizin/Dosyaların Oluşturulması ve Başlangıç İzin Kontrolü"

# /srv/işletim sistemleri ödev klasörü herkesin geçebileceği şekilde hazırlanır
mkdir -p "$(dirname "$CALISMA_ALANI")"
chmod 755 "$(dirname "$CALISMA_ALANI")"

rm -rf "$CALISMA_ALANI"
mkdir -p "$CALISMA_ALANI"/{sistem_konfigurasyon,kaynak_kodlar,ortak_belgeler,calistirilabilir_betikler}
chmod 755 "$CALISMA_ALANI"

echo "ROOT_API_KEY=TNKU-OS-2026-SECRET" > "$CALISMA_ALANI/sistem_konfigurasyon/gizli_ayarlar.conf"
echo "int main() { return 0; }"        > "$CALISMA_ALANI/kaynak_kodlar/cekirdek_modul.c"
echo "Proje genel duyuru ve teslim takvimi." > "$CALISMA_ALANI/ortak_belgeler/duyuru.txt"
printf '#!/bin/bash\necho "Servis kontrol edildi."\n' > "$CALISMA_ALANI/calistirilabilir_betikler/servis_kontrol.sh"

log_yaz "${SARI}" "Oluşturulan örnek dosyalar: gizli_ayarlar.conf, cekirdek_modul.c, duyuru.txt, servis_kontrol.sh"
log_yaz "${SARI}" "Sistem varsayılan umask değeri: $(umask)  (yeni dosyalar 666-umask, dizinler 777-umask ile oluşur)"

# Başlangıçta bilinçli olarak güvensiz izin (777) ve yanlış sahip
chmod -R 777 "$CALISMA_ALANI"
chown -R "$ASIL_KULLANICI:$ASIL_GRUP" "$CALISMA_ALANI"

log_yaz "${KIRMIZI}" "\n[UYARI] Başlangıçta tüm dosyalar güvensiz (777 - rwxrwxrwx) durumdadır!"
log_yaz "" "Başlangıç izin listesi:"
ls -lR "$CALISMA_ALANI" | sed 's/^/    /' | tee -a "$RAPOR_DOSYASI"

alt_baslik_yaz "Güvenlik Taraması (ÖNCE)"
guvenlik_taramasi "Düzenleme öncesi"

ekran_bekle
alt_baslik_yaz "Düzenleme ÖNCESİ Kullanıcı Erişim Matrisi (r=okuma, w=yazma, x=çalıştırma/giriş)"
for KULL in sistem_uzmani yazilimci_user denetci_user; do
    kullanici_erisim_kontrol "$KULL" "$CALISMA_ALANI/sistem_konfigurasyon/gizli_ayarlar.conf" "gizli_ayarlar.conf"
    kullanici_erisim_kontrol "$KULL" "$CALISMA_ALANI/kaynak_kodlar/cekirdek_modul.c"          "cekirdek_modul.c"
    kullanici_erisim_kontrol "$KULL" "$CALISMA_ALANI/ortak_belgeler/duyuru.txt"                "duyuru.txt"
done
log_yaz "${KIRMIZI}" "\n[SONUÇ] Herkes her dosyaya tam erişebiliyor. Bu bir güvenlik açığıdır."

# ==============================================================================
# BÖLÜM 3: İZİN KONTROLÜ VE POLİTİKAYA GÖRE OTOMATİK YETKİ DÜZENLEME
# ==============================================================================
baslik_yaz "BÖLÜM 3: Güvenlik Politikasına Göre İzin Kontrolü ve chmod/chown Uygulaması"

log_yaz "" "Uygulanacak politika:"
log_yaz "" "  Dizin / Dosya                         İzin   Sahip:Grup"
log_yaz "" "  sistem_konfigurasyon/                 700    sistem_uzmani:sistem_yoneticileri"
log_yaz "" "    gizli_ayarlar.conf                  600    sistem_uzmani:sistem_yoneticileri"
log_yaz "" "  kaynak_kodlar/                        750    yazilimci_user:yazilim_ekibi"
log_yaz "" "    cekirdek_modul.c                    640    yazilimci_user:yazilim_ekibi"
log_yaz "" "  ortak_belgeler/                       755    $ASIL_KULLANICI:sistem_yoneticileri"
log_yaz "" "    duyuru.txt                          644    $ASIL_KULLANICI:sistem_yoneticileri"
log_yaz "" "  calistirilabilir_betikler/            755    sistem_uzmani:sistem_yoneticileri"
log_yaz "" "    servis_kontrol.sh                   750    sistem_uzmani:sistem_yoneticileri"

ekran_bekle
alt_baslik_yaz "Dizinler"
izin_ve_sahiplik_denetle "$CALISMA_ALANI"                             "755" "root"           "root"                "Test ortamının kök dizini (kimse değiştirmemeli)"
izin_ve_sahiplik_denetle "$CALISMA_ALANI/sistem_konfigurasyon"        "700" "sistem_uzmani"  "sistem_yoneticileri" "Yalnızca sistem yöneticisine açık gizli dizin"
izin_ve_sahiplik_denetle "$CALISMA_ALANI/kaynak_kodlar"               "750" "yazilimci_user" "yazilim_ekibi"       "Geliştirici ve ekibine açık kod dizini"
izin_ve_sahiplik_denetle "$CALISMA_ALANI/ortak_belgeler"              "755" "$ASIL_KULLANICI" "sistem_yoneticileri" "Herkesin okuyabildiği ortak belgeler dizini"
izin_ve_sahiplik_denetle "$CALISMA_ALANI/calistirilabilir_betikler"   "755" "sistem_uzmani"  "sistem_yoneticileri" "Sistem betikleri dizini"

ekran_bekle
alt_baslik_yaz "Dosyalar"
izin_ve_sahiplik_denetle "$CALISMA_ALANI/sistem_konfigurasyon/gizli_ayarlar.conf"        "600" "sistem_uzmani"  "sistem_yoneticileri" "Kritik yapılandırma dosyası (rw-------)"
izin_ve_sahiplik_denetle "$CALISMA_ALANI/kaynak_kodlar/cekirdek_modul.c"                 "640" "yazilimci_user" "yazilim_ekibi"       "Kaynak kod dosyası (rw-r-----)"
izin_ve_sahiplik_denetle "$CALISMA_ALANI/ortak_belgeler/duyuru.txt"                      "644" "$ASIL_KULLANICI" "sistem_yoneticileri" "Genel duyuru dosyası (rw-r--r--)"
izin_ve_sahiplik_denetle "$CALISMA_ALANI/calistirilabilir_betikler/servis_kontrol.sh"    "750" "sistem_uzmani"  "sistem_yoneticileri" "Çalıştırılabilir yönetim betiği (rwxr-x---)"

alt_baslik_yaz "Doğrulama Testi: Zaten uygun olan dosyanın tekrar kontrolü (idempotent davranış)"
log_yaz "" "Beklenen: Hiçbir değişiklik yapılmamalı."
izin_ve_sahiplik_denetle "$CALISMA_ALANI/sistem_konfigurasyon/gizli_ayarlar.conf" "600" "sistem_uzmani" "sistem_yoneticileri" "Tekrar denetim testi"

# ==============================================================================
# BÖLÜM 4: SEMBOLİK chmod, chgrp, umask VE ÖZEL İZİN BİTLERİ (SUID / SGID / STICKY)
# ==============================================================================
baslik_yaz "BÖLÜM 4: Sembolik chmod, chgrp, umask ve Özel İzin Bitleri (SUID, SGID, Sticky)"

# ---- 4.1 Sembolik chmod (u, g, o, a) ----
alt_baslik_yaz "4.1 Sembolik chmod (u=sahip, g=grup, o=diğerleri, a=hepsi)"
HEDEF_DUYURU="$CALISMA_ALANI/ortak_belgeler/duyuru.txt"
log_yaz "" "Başlangıç                : $(stat -c '%A (%a)' "$HEDEF_DUYURU")"

chmod g+w,o-r "$HEDEF_DUYURU"
log_yaz "${YESIL}" "chmod g+w,o-r           : $(stat -c '%A (%a)' "$HEDEF_DUYURU")   (gruba yazma eklendi, diğerlerinden okuma alındı)"

chmod a+x "$HEDEF_DUYURU"
log_yaz "${YESIL}" "chmod a+x               : $(stat -c '%A (%a)' "$HEDEF_DUYURU")   (herkese çalıştırma eklendi)"

chmod a-x "$HEDEF_DUYURU"
log_yaz "${YESIL}" "chmod a-x               : $(stat -c '%A (%a)' "$HEDEF_DUYURU")   (çalıştırma hakkı herkesten alındı)"

chmod u=rw,g=r,o=r "$HEDEF_DUYURU"
log_yaz "${YESIL}" "chmod u=rw,g=r,o=r      : $(stat -c '%A (%a)' "$HEDEF_DUYURU")   (standart 644 politikasına dönüldü)"

# ---- 4.2 chgrp ----
alt_baslik_yaz "4.2 chgrp ile grup değiştirme"
log_yaz "" "Önce  : $(stat -c '%U:%G' "$HEDEF_DUYURU")"
chgrp yazilim_ekibi "$HEDEF_DUYURU"
log_yaz "${YESIL}" "chgrp yazilim_ekibi    : $(stat -c '%U:%G' "$HEDEF_DUYURU")"
chgrp sistem_yoneticileri "$HEDEF_DUYURU"
log_yaz "${YESIL}" "chgrp sistem_yoneticileri (geri alındı): $(stat -c '%U:%G' "$HEDEF_DUYURU")"

# ---- 4.3 umask ----
alt_baslik_yaz "4.3 umask etkisi (yeni dosyaların varsayılan izni)"
UMASK_DIZIN="$CALISMA_ALANI/umask_testi"
mkdir -p "$UMASK_DIZIN"
( umask 022; touch "$UMASK_DIZIN/umask022.txt" )
( umask 077; touch "$UMASK_DIZIN/umask077.txt" )
( umask 002; touch "$UMASK_DIZIN/umask002.txt" )
log_yaz "" "umask 022 -> dosya izni: $(stat -c '%a (%A)' "$UMASK_DIZIN/umask022.txt")   [666 - 022 = 644]"
log_yaz "" "umask 077 -> dosya izni: $(stat -c '%a (%A)' "$UMASK_DIZIN/umask077.txt")   [666 - 077 = 600]"
log_yaz "" "umask 002 -> dosya izni: $(stat -c '%a (%A)' "$UMASK_DIZIN/umask002.txt")   [666 - 002 = 664]"
rm -rf "$UMASK_DIZIN"

# ---- 4.4 SGID + Sticky Bit ----
ekran_bekle
alt_baslik_yaz "4.4 SGID + Sticky Bit (3775) - ortak_belgeler dizini"
chmod 3775 "$CALISMA_ALANI/ortak_belgeler"
log_yaz "${YESIL}" "chmod 3775 uygulandı -> $(stat -c '%A (%a)' "$CALISMA_ALANI/ortak_belgeler")   (rwxrwsr-t: 's'=SGID, 't'=Sticky)"

# SGID testi: dizinde oluşturulan dosya, kullanıcının grubunu değil dizinin grubunu alır
kullanici_olarak "$ASIL_KULLANICI" touch "$CALISMA_ALANI/ortak_belgeler/ekip_dosyasi.txt" 2>/dev/null
if [[ -f "$CALISMA_ALANI/ortak_belgeler/ekip_dosyasi.txt" ]]; then
    GRUP_SONUC=$(stat -c '%G' "$CALISMA_ALANI/ortak_belgeler/ekip_dosyasi.txt")
    log_yaz "" "SGID testi: $ASIL_KULLANICI'nın birincil grubu '$ASIL_GRUP' olduğu halde, yeni dosya grubu: $GRUP_SONUC"
    if [[ "$GRUP_SONUC" == "sistem_yoneticileri" ]]; then
        log_yaz "${YESIL}" "  [BAŞARILI] SGID çalışıyor: dosya, dizinin grubunu (sistem_yoneticileri) miras aldı."
    else
        log_yaz "${KIRMIZI}" "  [HATA] SGID beklenen şekilde çalışmadı."
    fi
fi

# Sticky bit testi: yetkili grup üyesi bile başkasının dosyasını silemez
kullanici_olarak sistem_uzmani rm -f "$CALISMA_ALANI/ortak_belgeler/duyuru.txt" 2>/dev/null
if [[ -f "$CALISMA_ALANI/ortak_belgeler/duyuru.txt" ]]; then
    log_yaz "${YESIL}" "Sticky testi: sistem_uzmani (dizinde yazma hakkı var) $ASIL_KULLANICI'nın duyuru.txt dosyasını SİLEMEDİ -> [BAŞARILI]"
else
    log_yaz "${KIRMIZI}" "Sticky testi: duyuru.txt silindi! -> [HATA]"
    echo "Proje genel duyuru ve teslim takvimi." > "$HEDEF_DUYURU"
    chown "$ASIL_KULLANICI:sistem_yoneticileri" "$HEDEF_DUYURU"; chmod 644 "$HEDEF_DUYURU"
fi

# ---- 4.5 SUID ----
alt_baslik_yaz "4.5 SUID biti (4750) - servis_kontrol.sh"
HEDEF_BETIK="$CALISMA_ALANI/calistirilabilir_betikler/servis_kontrol.sh"
chmod 4750 "$HEDEF_BETIK"
log_yaz "${YESIL}" "chmod 4750 uygulandı -> $(stat -c '%A (%a)' "$HEDEF_BETIK")   ('s' = çalıştıran kişi, dosya SAHİBİNİN yetkisiyle çalışır)"
log_yaz "${SARI}" "  Not: Linux çekirdeği betiklerde (script) SUID'i yok sayar; SUID yalnızca derlenmiş ikili dosyalarda (örn. /usr/bin/passwd) etkilidir."
log_yaz "" "  Örnek gerçek SUID dosyası: $(stat -c '%n %A (%a)' /usr/bin/passwd 2>/dev/null)"
chmod 750 "$HEDEF_BETIK"
log_yaz "${YESIL}" "  Güvenlik gereği SUID biti kaldırıldı, politika izni geri yüklendi -> $(stat -c '%A (%a)' "$HEDEF_BETIK")"

# ==============================================================================
# BÖLÜM 5: YETKİ DÜZENLEMESİ SONRASI ERİŞİM DOĞRULAMASI (SONRA)
# ==============================================================================
baslik_yaz "BÖLÜM 5: Yetki Düzenlemesi SONRASI Kullanıcı Erişim Doğrulama Matrisi"

log_yaz "" "Her satırda gerçek erişim sonucu, politikadan beklenen sonuçla karşılaştırılır."

alt_baslik_yaz "5.1 Dizin erişimleri"
# kullanıcı | hedef | etiket | beklenen
kullanici_erisim_kontrol sistem_uzmani  "$CALISMA_ALANI/sistem_konfigurasyon" "sistem_konfigurasyon/ (700)" "rwx"
kullanici_erisim_kontrol yazilimci_user "$CALISMA_ALANI/sistem_konfigurasyon" "sistem_konfigurasyon/ (700)" "---"
kullanici_erisim_kontrol denetci_user   "$CALISMA_ALANI/sistem_konfigurasyon" "sistem_konfigurasyon/ (700)" "---"

kullanici_erisim_kontrol sistem_uzmani  "$CALISMA_ALANI/kaynak_kodlar" "kaynak_kodlar/ (750)" "---"
kullanici_erisim_kontrol yazilimci_user "$CALISMA_ALANI/kaynak_kodlar" "kaynak_kodlar/ (750)" "rwx"
kullanici_erisim_kontrol denetci_user   "$CALISMA_ALANI/kaynak_kodlar" "kaynak_kodlar/ (750)" "---"

kullanici_erisim_kontrol sistem_uzmani  "$CALISMA_ALANI/ortak_belgeler" "ortak_belgeler/ (3775)" "rwx"
kullanici_erisim_kontrol yazilimci_user "$CALISMA_ALANI/ortak_belgeler" "ortak_belgeler/ (3775)" "r-x"
kullanici_erisim_kontrol denetci_user   "$CALISMA_ALANI/ortak_belgeler" "ortak_belgeler/ (3775)" "r-x"

ekran_bekle
alt_baslik_yaz "5.2 Dosya erişimleri"
kullanici_erisim_kontrol sistem_uzmani  "$CALISMA_ALANI/sistem_konfigurasyon/gizli_ayarlar.conf" "gizli_ayarlar.conf (600)" "rw-"
kullanici_erisim_kontrol yazilimci_user "$CALISMA_ALANI/sistem_konfigurasyon/gizli_ayarlar.conf" "gizli_ayarlar.conf (600)" "---"
kullanici_erisim_kontrol denetci_user   "$CALISMA_ALANI/sistem_konfigurasyon/gizli_ayarlar.conf" "gizli_ayarlar.conf (600)" "---"

kullanici_erisim_kontrol sistem_uzmani  "$CALISMA_ALANI/kaynak_kodlar/cekirdek_modul.c" "cekirdek_modul.c (640)" "---"
kullanici_erisim_kontrol yazilimci_user "$CALISMA_ALANI/kaynak_kodlar/cekirdek_modul.c" "cekirdek_modul.c (640)" "rw-"
kullanici_erisim_kontrol denetci_user   "$CALISMA_ALANI/kaynak_kodlar/cekirdek_modul.c" "cekirdek_modul.c (640)" "---"

kullanici_erisim_kontrol sistem_uzmani  "$CALISMA_ALANI/ortak_belgeler/duyuru.txt" "duyuru.txt (644)" "r--"
kullanici_erisim_kontrol yazilimci_user "$CALISMA_ALANI/ortak_belgeler/duyuru.txt" "duyuru.txt (644)" "r--"
kullanici_erisim_kontrol denetci_user   "$CALISMA_ALANI/ortak_belgeler/duyuru.txt" "duyuru.txt (644)" "r--"

kullanici_erisim_kontrol sistem_uzmani  "$CALISMA_ALANI/calistirilabilir_betikler/servis_kontrol.sh" "servis_kontrol.sh (750)" "rwx"
kullanici_erisim_kontrol yazilimci_user "$CALISMA_ALANI/calistirilabilir_betikler/servis_kontrol.sh" "servis_kontrol.sh (750)" "---"
kullanici_erisim_kontrol denetci_user   "$CALISMA_ALANI/calistirilabilir_betikler/servis_kontrol.sh" "servis_kontrol.sh (750)" "---"

alt_baslik_yaz "5.3 Güvenlik Taraması (SONRA)"
guvenlik_taramasi "Düzenleme sonrası"

# ==============================================================================
# BÖLÜM 6: KULLANICI HAK DENETİMİ - EKSİK HAKKI TESPİT ET VE DÜZELT
# (Ödevin ana senaryosu: "kullanıcı belirli izne sahip mi? Değilse izni değiştir")
# ==============================================================================
baslik_yaz "BÖLÜM 6: Kullanıcı Hak Denetimi - Eksik Hakkı Tespit Et ve Düzelt"

log_yaz "" "Bu bölümde 'kullanıcı belirli bir izne sahip mi?' sorusu gerçek erişim testiyle sorulur."
log_yaz "" "Hak eksikse chmod veya usermod ile düzeltilir, ardından yeniden test edilir."

# ---- 6.1 Eksik yazma hakkı -> chmod g+w ----
alt_baslik_yaz "6.1 Senaryo: sistem_uzmani, ekip_dosyasi.txt dosyasını okuyabilmeli VE yazabilmeli (rw)"
EKIP_DOSYASI="$CALISMA_ALANI/ortak_belgeler/ekip_dosyasi.txt"
if [[ -f "$EKIP_DOSYASI" ]]; then
    HAK_KONTROL=$((HAK_KONTROL + 1))
    log_yaz "" "Mevcut durum: $(stat -c '%A (%a) %U:%G' "$EKIP_DOSYASI")"
    if hak_var_mi sistem_uzmani "$EKIP_DOSYASI" rw; then
        log_yaz "${YESIL}" "[UYGUN] sistem_uzmani zaten okuma ve yazma hakkına sahip."
    else
        log_yaz "${SARI}" "[EKSİK HAK] sistem_uzmani yazamıyor (dosya 644, grup yetkisi yalnızca okuma)."
        log_yaz "${SARI}" "  Çözüm: dosyanın grubu sistem_yoneticileri olduğu için 'chmod g+w' uygulanıyor..."
        chmod g+w "$EKIP_DOSYASI"
        if hak_var_mi sistem_uzmani "$EKIP_DOSYASI" rw; then
            HAK_DUZELTILEN=$((HAK_DUZELTILEN + 1))
            log_yaz "${YESIL}" "[DÜZELTİLDİ] Yeni durum: $(stat -c '%A (%a)' "$EKIP_DOSYASI") -> sistem_uzmani artık rw hakkına sahip."
        else
            log_yaz "${KIRMIZI}" "[BAŞARISIZ] Hak verilemedi."
        fi
    fi
fi

# ---- 6.2 Eksik okuma hakkı -> grup üyeliği (usermod) ----
alt_baslik_yaz "6.2 Senaryo: sistem_uzmani, kod incelemesi için cekirdek_modul.c dosyasını okuyabilmeli (r)"
KAYNAK_KOD="$CALISMA_ALANI/kaynak_kodlar/cekirdek_modul.c"
HAK_KONTROL=$((HAK_KONTROL + 1))
if hak_var_mi sistem_uzmani "$KAYNAK_KOD" r; then
    log_yaz "${YESIL}" "[UYGUN] sistem_uzmani zaten okuyabiliyor."
else
    log_yaz "${SARI}" "[EKSİK HAK] sistem_uzmani dosyayı okuyamıyor (dosya 640, grup: yazilim_ekibi, sistem_uzmani üye değil)."
    log_yaz "${SARI}" "  Çözüm: dosya izni gevşetilmez; kullanıcı 'usermod -aG yazilim_ekibi' ile gruba eklenir (en az yetki ilkesi)."
    usermod -aG yazilim_ekibi sistem_uzmani
    log_yaz "" "  Yeni kimlik: $(id sistem_uzmani)"
    if hak_var_mi sistem_uzmani "$KAYNAK_KOD" r; then
        HAK_DUZELTILEN=$((HAK_DUZELTILEN + 1))
        log_yaz "${YESIL}" "[DÜZELTİLDİ] sistem_uzmani artık cekirdek_modul.c dosyasını okuyabiliyor."
    else
        log_yaz "${KIRMIZI}" "[BAŞARISIZ] Hak verilemedi."
    fi
    # Geri alma: Bölüm 5 politikasının bozulmaması için geçici yetki kaldırılır
    gpasswd -d sistem_uzmani yazilim_ekibi >/dev/null 2>&1
    if hak_var_mi sistem_uzmani "$KAYNAK_KOD" r; then
        log_yaz "${KIRMIZI}" "  [HATA] Geçici yetki geri alınamadı."
    else
        log_yaz "${TURKUAZ}" "  [GERİ ALINDI] Geçici yetki kaldırıldı (gpasswd -d). Erişim tekrar kapalı: $(id sistem_uzmani)"
    fi
fi

# ---- 6.3 Olmaması gereken hak ----
alt_baslik_yaz "6.3 Senaryo: denetci_user, gizli_ayarlar.conf dosyasını OKUYAMAMALI (olmaması gereken hak)"
GIZLI="$CALISMA_ALANI/sistem_konfigurasyon/gizli_ayarlar.conf"
HAK_KONTROL=$((HAK_KONTROL + 1))
if hak_var_mi denetci_user "$GIZLI" r; then
    log_yaz "${KIRMIZI}" "[GÜVENLİK AÇIĞI] denetci_user gizli dosyayı okuyabiliyor! 'chmod o-rwx' uygulanıyor..."
    chmod o-rwx "$GIZLI"
    hak_var_mi denetci_user "$GIZLI" r || { HAK_DUZELTILEN=$((HAK_DUZELTILEN + 1)); log_yaz "${YESIL}" "[DÜZELTİLDİ] Erişim kapatıldı."; }
else
    log_yaz "${YESIL}" "[UYGUN] denetci_user gizli dosyayı okuyamıyor. Politika sağlanıyor."
fi

# ==============================================================================
# BÖLÜM 7: NİHAİ İZİN VE METADATA ÖZET TABLOSU (stat ANALİZİ)
# ==============================================================================
baslik_yaz "BÖLÜM 7: Nihai Dosya Sistemi İzin ve Sahiplik Özet Tablosu"

{
    printf "%-26s | %-5s | %-11s | %-24s | %-26s | %-8s\n" \
           "DOSYA / DIZIN ADI" "OCTAL" "SEMBOLIK" "SAHIP (UID)" "GRUP (GID)" "INODE"
    echo "---------------------------------------------------------------------------------------------------------------------"

    for YOL in \
        "$CALISMA_ALANI/sistem_konfigurasyon" \
        "$CALISMA_ALANI/sistem_konfigurasyon/gizli_ayarlar.conf" \
        "$CALISMA_ALANI/kaynak_kodlar" \
        "$CALISMA_ALANI/kaynak_kodlar/cekirdek_modul.c" \
        "$CALISMA_ALANI/ortak_belgeler" \
        "$CALISMA_ALANI/ortak_belgeler/duyuru.txt" \
        "$CALISMA_ALANI/ortak_belgeler/ekip_dosyasi.txt" \
        "$CALISMA_ALANI/calistirilabilir_betikler" \
        "$CALISMA_ALANI/calistirilabilir_betikler/servis_kontrol.sh"
    do
        [[ -e "$YOL" ]] || continue
        printf "%-26s | %-5s | %-11s | %-24s | %-26s | %-8s\n" \
               "$(basename "$YOL")" \
               "$(stat -c '%a' "$YOL")" \
               "$(stat -c '%A' "$YOL")" \
               "$(stat -c '%U(%u)' "$YOL")" \
               "$(stat -c '%G(%g)' "$YOL")" \
               "$(stat -c '%i' "$YOL")"
    done
} | tee -a "$RAPOR_DOSYASI"

# ==============================================================================
# BÖLÜM 8: GENEL SONUÇ VE İSTATİSTİKLER
# ==============================================================================
baslik_yaz "BÖLÜM 8: Genel Sonuç ve İstatistikler"

log_yaz "" "İzin (chmod) denetimi   : $DUZELTILEN_IZIN düzeltildi, $UYGUN_IZIN zaten uygundu"
log_yaz "" "Sahiplik (chown) denetimi: $DUZELTILEN_SAHIP düzeltildi, $UYGUN_SAHIP zaten uygundu"
log_yaz "" "Kullanıcı hak senaryoları : $HAK_KONTROL senaryo | $HAK_DUZELTILEN hak eksiği düzeltildi"
log_yaz "" "Erişim doğrulama testleri : $TOPLAM_TEST test | $BASARILI_TEST doğru | $BASARISIZ_TEST hatalı"

if [[ $BASARISIZ_TEST -eq 0 ]]; then
    log_yaz "${YESIL}${KALIN}" "\n[SONUÇ] Tüm erişim testleri politika ile uyumlu. En az yetki (least privilege) ilkesi sağlandı."
else
    log_yaz "${KIRMIZI}${KALIN}" "\n[SONUÇ] $BASARISIZ_TEST test beklenen sonucu vermedi. Yukarıdaki [HATALI] satırlarını inceleyin."
fi

# Rapor dosyasının sahipliğini gerçek kullanıcıya ver
chown "$ASIL_KULLANICI:$ASIL_GRUP" "$RAPOR_DOSYASI"

echo ""
log_yaz "${YESIL}${KALIN}" "[BAŞARILI] İşletim Sistemi Güvenliği: Kullanıcı Hakları Yönetimi betiği tamamlandı."
log_yaz "${YESIL}" "Test ortamı : $CALISMA_ALANI"
log_yaz "${YESIL}" "Rapor dosyası: $RAPOR_DOSYASI"

# ==============================================================================
# İSTEĞE BAĞLI TEMİZLİK: Test kullanıcılarını ve gruplarını sil
# ==============================================================================
echo ""
CEVAP="h"
read -r -t 30 -p "Test kullanıcıları ve grupları silinsin mi? (e/H) [30 sn sonra otomatik 'H']: " CEVAP
echo ""
if [[ "${CEVAP,,}" == "e" ]]; then
    for KULL in sistem_uzmani yazilimci_user denetci_user; do
        userdel "$KULL" 2>/dev/null && log_yaz "${YESIL}" "[SİLİNDİ] Kullanıcı: $KULL"
    done
    for GRUP in sistem_yoneticileri yazilim_ekibi; do
        groupdel "$GRUP" 2>/dev/null && log_yaz "${YESIL}" "[SİLİNDİ] Grup: $GRUP"
    done
    log_yaz "${SARI}" "Not: Test dizinindeki dosyalar artık sahibi olmayan (UID numaralı) dosyalar olarak kalır."
else
    log_yaz "${TURKUAZ}" "Test kullanıcıları ve grupları korundu. Elle silmek için: sudo userdel <kullanıcı> ; sudo groupdel <grup>"
fi
