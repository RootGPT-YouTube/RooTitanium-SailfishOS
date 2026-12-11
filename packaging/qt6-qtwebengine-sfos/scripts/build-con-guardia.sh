#!/bin/bash
# Build completa qt6-qtwebengine (versione dallo spec) con guardia termica VRM.
#
# Uso: ./build-con-guardia.sh                  (regime di serie: J=12, soglia 85°C)
#      J=16 SOGLIA_STOP=90 ./build-con-guardia.sh   (giro piu' spinto, presidiato)
#
# TARGETS_OVR="A B": costruisce solo quei target (es. senza QtPdf, che il bundle non usa).
# - Lancia `cmake --build . -j$J` nel target 5.1 aarch64 via sfdk (build dir
#   già configurata, vedi configure-only.sh se serve ripartire da zero).
# - Ogni INTERVALLO s legge la temperatura VRM (sensors it8689-isa-0a40).
# - >= SOGLIA_STOP °C: strozza l'engine docker a 2 core (docker update --cpus 2).
#   NON si usa SIGSTOP/docker pause: congelerebbe anche sshd dell'engine e
#   la sessione sfdk cadrebbe, uccidendo la build. Con 2 core il calore
#   crolla ma la connessione resta viva.
# - <= SOGLIA_RIPRESA °C: torna a CORE_PIENI core (mai --cpus 0, vedi nota sotto).
# - Anti-stallo: ogni 15 min verifica che il log della build cresca e che
#   l'avanzamento [n/m] si muova; se tutto è fermo logga un ALLARME con
#   diagnostica (CPU processi engine, coda del log) e manda notify-send.
#   NON uccide mai la build da solo: un falso positivo (es. link finale
#   lungo) costerebbe ore. Sta all'utente decidere guardando la diagnostica:
#   processi a CPU alta = probabile lavoro lungo legittimo; tutti ~0% = stallo.
#
# Log: build.log (output build), guardia-vrm.log (eventi termici+stallo).
# Niente sospensione finché lo script gira (11 dic 2026: un clic su «Sospendi» nella schermata
# di blocco ha congelato il PC per due ore in mezzo al lavoro). Lo script si rilancia da solo
# dentro systemd-inhibit: logind rifiuta sospensione e inattività finché non esce.
if [ -z "${RT_NO_SLEEP:-}" ] && command -v systemd-inhibit >/dev/null 2>&1; then
    export RT_NO_SLEEP=1
    exec systemd-inhibit --what=sleep:idle --mode=block --who="$(basename "$0")" \
        --why="build o guardia VRM in corso" "$0" "$@"
fi


set -u

# Root del repo, derivata dalla posizione dello script (scripts/ è 3 livelli sotto)
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
# Versione del motore: si legge dallo spec, così build e pacchetto non divergono.
# Si può forzare con VER=6.8.3 ./build-con-guardia.sh (es. per ricompilare il
# tree vecchio senza toccare lo spec).
VER=${VER:-$(sed -n 's/^Version: *//p' "$REPO/packaging/qt6-qtwebengine-sfos/rpm/qt6-qtwebengine.spec" | head -1)}
[ -n "$VER" ] || { echo "ERRORE: versione non determinata (spec illeggibile?)"; exit 1; }
# ARCH=armv7hl ./build-con-guardia.sh = motore a 32 bit (albero build-armv7hl/)
ARCH=${ARCH:-aarch64}
case "$ARCH" in
  aarch64) TOPDIR=build ;;
  armv7hl) TOPDIR=build-armv7hl ;;
  *) echo "ERRORE: ARCH sconosciuta: $ARCH"; exit 1 ;;
esac
# Chromium 140 (task 2.5 #6): BUILDDIR_OVR/TARGET_OVR/LOGDIR_OVR puntano alla
# build fuori dai sorgenti nel target …-qt612
BUILDDIR=${BUILDDIR_OVR:-$REPO/packaging/qt6-qtwebengine-sfos/$TOPDIR/BUILD/qt6-qtwebengine-$VER/upstream}
TARGET=${TARGET_OVR:-SailfishOS-5.1.0.11-$ARCH}
ENGINE=sailfish-sdk-build-engine_RootGPT
CHIP=it8689-isa-0a40

# Tutti regolabili dall'ambiente, per provare regimi diversi senza toccare il
# codice:  J=16 SOGLIA_STOP=90 ./build-con-guardia.sh
SOGLIA_STOP=${SOGLIA_STOP:-85}      # °C: sopra questa, throttle a CORE_RIDOTTI
SOGLIA_RIPRESA=${SOGLIA_RIPRESA:-60} # °C: sotto questa, ripristino a CORE_PIENI
INTERVALLO=${INTERVALLO:-20}         # secondi tra le letture
CORE_RIDOTTI=${CORE_RIDOTTI:-2}
CORE_PIENI=${CORE_PIENI:-${J:-12}}   # regime stazionario (12 core: VRM ~73-77°C)
J=${J:-12}                           # parallelismo di ninja
STALL_FINESTRA=${STALL_FINESTRA:-900} # secondi (15 min) tra i controlli anti-stallo

# ⚠️ Scheda: Gigabyte B550M DS3H con un 5950X — VRM piccolo per questa CPU, con
# dissipazione modesta. Il thermistor "VRM" legge il PCB, non la giunzione dei
# MOSFET, che sta parecchio piu' in alto. Storico misurato: a J=16 il picco reale
# e' stato 85°C con appena 2 throttle in tutta la build di luglio, a J=12 si sta
# piatti sui 73-77°C. Alzare la soglia oltre ~90 non serve a niente di utile:
# a J=16 bastano 88-90 per non throttlare mai.

LOGDIR=${LOGDIR_OVR:-$REPO/packaging/qt6-qtwebengine-sfos/$TOPDIR}   # log separati per arch
BUILDLOG=${BUILDLOG:-$LOGDIR/build.log}
GUARDLOG=$LOGDIR/guardia-vrm.log

leggi_vrm() { sensors "$CHIP" 2>/dev/null | awk -F'[+.]' '/^VRM:/ {print $2}'; }

nota() { echo "$(date '+%F %T')  $*" | tee -a "$GUARDLOG"; }

ripristina_cpu() { docker update --cpus "$CORE_PIENI" "$ENGINE" >/dev/null 2>&1; }
# NOTA (bug scoperto 7 lug 18:21): "docker update --cpus 0" NON rimuove il
# limite su questo container (resta a NanoCpus del set precedente, es. 2 core,
# nonostante il log dica "ripristinati tutti i core"). Fix: usare un valore
# esplicito. Regime stazionario a 12 core (test 7 lug 19:xx: VRM piatto ~73-74°C
# senza oscillazioni 16<->2; picco piu' basso, mobo meno stressata) — vedi
# richiesta utente. La soglia 85->2 core resta come rete di sicurezza.

# --- controlli preliminari -------------------------------------------------
[ -d "$BUILDDIR" ] || { echo "ERRORE: build dir mancante: $BUILDDIR"; exit 1; }
t=$(leggi_vrm)
[ -n "$t" ] || { echo "ERRORE: lettura VRM fallita (sensors $CHIP)"; exit 1; }
command -v sfdk >/dev/null || PATH=$PATH:$HOME/SailfishOS/bin
command -v sfdk >/dev/null || { echo "ERRORE: sfdk non trovato"; exit 1; }

# --- ninja interno: limite di parallelismo ---------------------------------
# QtWebEngine lancia un ninja INTERNO per Chromium (righe "/usr/bin/ninja -C
# …/src/core/Release/<arch>" in build.ninja). Senza -j usa nproc dell'host +2
# = 34 compilazioni, che sommate al -j$J esterno esauriscono la RAM (build
# uccisa il 10 ott). Il -j10 si mette a mano in build.ninja, ma quando un
# CMakeLists del motore cambia cmake si riconfigura DENTRO "cmake --build",
# riscrive build.ninja senza -j e parte subito (18 ott, patch 0309): un
# controllo prima del lancio non lo vedrebbe. Quindi: si fa rigenerare
# build.ninja da solo (target build.ninja, non compila niente; se è già
# aggiornato è un no-op), si rimette il -j e solo dopo parte la build.
# NINJA_INTERNO_J=0 salta il controllo.
NINJA_INTERNO_J=${NINJA_INTERNO_J:-10}
fissa_ninja_interno() {
    local f=$BUILDDIR/build.ninja senza con
    nota "build.ninja: rigenerazione se serve, poi controllo del -j del ninja interno"
    docker exec -u mersdk "$ENGINE" bash -lc "cd $BUILDDIR && sb2 -t $TARGET cmake --build . --target build.ninja" \
        >>"$GUARDLOG" 2>&1 || { nota "ERRORE: rigenerazione di build.ninja fallita"; return 1; }
    sed -i -E "s#(/usr/bin/ninja) -C #\1 -j$NINJA_INTERNO_J -C #g" "$f"
    senza=$(grep -cE '/usr/bin/ninja -C ' "$f")
    con=$(grep -c "/usr/bin/ninja -j$NINJA_INTERNO_J -C " "$f")
    if [ "$senza" -ne 0 ]; then
        nota "ERRORE: $senza righe del ninja interno ancora senza -j in $f"; return 1
    fi
    [ "$con" -eq 0 ] && nota "ATTENZIONE: nessuna riga del ninja interno in $f (formato cambiato?)"
    nota "ninja interno: $con righe con -j$NINJA_INTERNO_J"
    fissa_regen_gn
}

# --- rigenerazione di gn nel ninja interno (29 nov 2026) --------------------
# gn scrive nella regola che rigenera il SUO build.ninja il proprio percorso
# reale, cioè install/bin/gn.real (binario aarch64/armv7). Quella regola gira
# sotto il qemu di sb2 e va in std::bad_alloc appena un BUILD.gn cambia (patch
# 0312, libvpx). Va fatta passare dal wrapper install/bin/gn (qemu 10
# dell'host) e con percorso ASSOLUTO: il wrapper deriva da $0 il percorso di
# py-sb2.sh, e un percorso relativo cambia il testo di tutti i comandi in
# toolchain.ninja → ninja vuole ricompilare l'intero motore (17.419 passi
# invece di ~1.400, visto il 29 nov).
fissa_regen_gn() {
    local g=$BUILDDIR/install/bin/gn n
    for n in "$BUILDDIR"/src/*/Release/*/build.ninja; do
        [ -f "$n" ] || continue
        if grep -q 'install/bin/gn\.real ' "$n"; then
            sed -i -E "s#command = [^ ]*install/bin/gn\.real #command = $g #" "$n"
            nota "rigenerazione gn: ${n#$BUILDDIR/} ora passa dal wrapper $g"
        fi
    done
}
if [ "$NINJA_INTERNO_J" != 0 ]; then
    fissa_ninja_interno || exit 1
fi

ripristina_cpu   # imposta subito il regime stazionario (${CORE_PIENI} core)
nota "=== Avvio build $ARCH -j${J} via sb2 (cross-gcc NATIVO) con guardia VRM (regime ${CORE_PIENI} core, ninja -j${J}, throttle >=${SOGLIA_STOP}°C -> ${CORE_RIDOTTI} core, ripresa <=${SOGLIA_RIPRESA}°C). VRM ora: ${t}°C ==="

# --- build in background ---------------------------------------------------
# sb2 mappa /usr/bin/c++ sul cross-compiler host-nativo (opt/cross, gcc 13.4.0):
# niente emulazione qemu -> ~5-10x piu' veloce E niente tetto ~4 GB/processo di
# qemu (i mega-TU tipo browser_interface_binders compilano). cmake/ninja girano
# emulati (leggeri); i compile vanno nativi. Eseguito come utente mersdk (owner
# dei target sb2). J = concorrenza allineata ai core concessi (RAM piu sicura coi
# compile nativi che possono usare fino a ~4 GB ciascuno).
docker exec -u mersdk "$ENGINE" bash -lc "cd $BUILDDIR && sb2 -t $TARGET cmake --build . -j$J --verbose ${TARGETS_OVR:+--target $TARGETS_OVR}" \
    >"$BUILDLOG" 2>&1 &
BUILD_PID=$!

trap 'nota "Interruzione richiesta: termino la build."; kill $BUILD_PID 2>/dev/null; ripristina_cpu; exit 130' INT TERM

# --- loop di guardia -------------------------------------------------------
ridotto=0
pause_totali=0
ultimo_report=0
stall_prec_size=-1
stall_prec_marca=""
stall_ultimo_check=$(date +%s)
stall_conta=0
while kill -0 "$BUILD_PID" 2>/dev/null; do
    t=$(leggi_vrm)
    if [ -n "$t" ]; then
        if [ "$ridotto" -eq 0 ] && [ "$t" -ge "$SOGLIA_STOP" ]; then
            docker update --cpus "$CORE_RIDOTTI" "$ENGINE" >/dev/null
            ridotto=1
            pause_totali=$((pause_totali + 1))
            nota "VRM ${t}°C >= ${SOGLIA_STOP}°C: engine ridotto a ${CORE_RIDOTTI} core (pausa n.${pause_totali})"
        elif [ "$ridotto" -eq 1 ] && [ "$t" -le "$SOGLIA_RIPRESA" ]; then
            ripristina_cpu
            ridotto=0
            nota "VRM ${t}°C <= ${SOGLIA_RIPRESA}°C: ripristinati tutti i core"
        fi
        # battito nel log ogni ~5 minuti
        adesso=$(date +%s)
        if [ $((adesso - ultimo_report)) -ge 300 ]; then
            stato=$([ "$ridotto" -eq 1 ] && echo "RIDOTTO" || echo "pieno")
            ultima_riga=$(grep -oE '\[[0-9]+/[0-9]+\]' "$BUILDLOG" | tail -1)
            nota "VRM ${t}°C, regime ${stato}, avanzamento ${ultima_riga:-n/d}"
            ultimo_report=$adesso
        fi
    else
        nota "ATTENZIONE: lettura VRM fallita, riprovo"
    fi

    # controllo anti-stallo ogni STALL_FINESTRA secondi
    adesso=$(date +%s)
    if [ $((adesso - stall_ultimo_check)) -ge "$STALL_FINESTRA" ]; then
        if [ "$ridotto" -eq 1 ]; then
            # a 2 core l'avanzamento lentissimo è normale: salto il controllo
            stall_ultimo_check=$adesso
        else
            size=$(stat -c %s "$BUILDLOG" 2>/dev/null || echo 0)
            marca=$(grep -oE '\[[0-9]+/[0-9]+\]' "$BUILDLOG" | tail -1)
            if [ "$size" -eq "$stall_prec_size" ] && [ "$marca" = "$stall_prec_marca" ]; then
                stall_conta=$((stall_conta + 1))
                nota "⚠️ ALLARME STALLO n.${stall_conta}: nessun output da $((STALL_FINESTRA / 60)) min (log fermo a ${size} byte, ultimo passo ${marca:-n/d})"
                nota "Diagnostica — processi engine per CPU (alta = lavoro lungo legittimo, tutti ~0 = stallo vero):"
                docker top "$ENGINE" -eo pid,pcpu,etime,comm --sort=-pcpu 2>/dev/null | head -8 | tee -a "$GUARDLOG"
                nota "Diagnostica — ultime righe del build log:"
                tail -c 500 "$BUILDLOG" | tail -3 | tee -a "$GUARDLOG"
                command -v notify-send >/dev/null 2>&1 && \
                    notify-send -u critical "RooTitanium build" "Possibile stallo (allarme n.${stall_conta}): nessun avanzamento da $((stall_conta * STALL_FINESTRA / 60)) min"
            else
                [ "$stall_conta" -gt 0 ] && nota "Avanzamento ripreso dopo ${stall_conta} allarmi: rientro allarme stallo"
                stall_conta=0
            fi
            stall_prec_size=$size
            stall_prec_marca=$marca
            stall_ultimo_check=$adesso
        fi
    fi
    sleep "$INTERVALLO"
done

wait "$BUILD_PID"
rc=$?
ripristina_cpu
if [ "$rc" -eq 0 ]; then
    nota "=== BUILD COMPLETATA (exit 0). Pause termiche totali: ${pause_totali} ==="
else
    nota "=== BUILD FALLITA (exit ${rc}). Pause termiche: ${pause_totali}. Vedi ${BUILDLOG} ==="
fi
exit "$rc"
