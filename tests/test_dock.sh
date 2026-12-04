#!/bin/bash
# Tests de `dock sweep` (docker_rmi_none) avec un faux docker dans le PATH — aucun appel docker réel.
# Demande du 04/12/2026 : `dock sweep` sortait en code 1 sans rien à faire — docker_rmi_none
# visait les couches intermédiaires (`docker images -a | grep none`), que docker refuse de
# supprimer (« image has dependent child images »), au lieu des images orphelines (dangling).
# Lancement : bash ~/bin/public/tests/test_dock.sh

DOCK="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/dock"
OK=0; ECHECS=0
ok()    { OK=$((OK + 1)); }
echec() { ECHECS=$((ECHECS + 1)); echo "ECHEC : $*"; }

# faux docker : DANGLING = ids orphelins ; `images -a` liste en plus une couche intermédiaire
# <none> que rmi refuse ; chaque rmi est journalisé dans $JOURNAL
faux_docker() {
	local dir=$1
	cat > "$dir/docker" <<'EOF'
#!/bin/bash
case "$1" in
images)
	if [ "$*" = "images -f dangling=true -q" ] || [ "$*" = "images -q -f dangling=true" ]; then
		for i in $DANGLING; do echo "$i"; done
	elif [ "$2" = "-a" ]; then
		echo "REPOSITORY TAG IMAGE ID CREATED SIZE"
		echo "<none> <none> couche1 1h 10MB"
		for i in $DANGLING; do echo "<none> <none> $i 1h 10MB"; done
	else
		echo "REPOSITORY TAG IMAGE ID CREATED SIZE"
	fi ;;
rmi)
	shift
	[ $# -eq 0 ] && { echo '"docker rmi" requires at least 1 argument.' >&2; exit 1; }
	echo "rmi $*" >> "$JOURNAL"
	for i in "$@"; do
		[ "$i" = couche1 ] && { echo "Error: conflict: unable to delete $i - image has dependent child images" >&2; exit 1; }
	done ;;
ps) ;;
esac
exit 0
EOF
	chmod +x "$dir/docker"
}

lancer() { # lancer <dangling> → code, sortie dans $SORTIE, journal dans $JOURNAL
	local t; t=$(mktemp -d); faux_docker "$t"
	JOURNAL="$t/journal"; : > "$JOURNAL"
	SORTIE=$(PATH="$t:$PATH" DANGLING="$1" JOURNAL="$JOURNAL" bash "$DOCK" sweep 2>&1)
	CODE=$?
	RMI=$(cat "$JOURNAL"); rm -rf "$t"
}

# 1. rien d'orphelin, seulement des couches intermédiaires : code 0, aucune tentative sur la couche
lancer ""
[ "$CODE" -eq 0 ] && ok || echec "sans orphelin : code $CODE (attendu 0) — $SORTIE"
case "$RMI" in *couche1*) echec "sans orphelin : couche intermédiaire visée ($RMI)" ;; *) ok ;; esac

# 2. images orphelines : supprimées, code 0, couche intermédiaire jamais visée
lancer "orph1 orph2"
[ "$CODE" -eq 0 ] && ok || echec "avec orphelins : code $CODE (attendu 0) — $SORTIE"
case "$RMI" in *orph1*orph2*) ok ;; *) echec "avec orphelins : non supprimés ($RMI)" ;; esac
case "$RMI" in *couche1*) echec "avec orphelins : couche intermédiaire visée ($RMI)" ;; *) ok ;; esac

echo "OK=$OK ECHECS=$ECHECS"
[ "$ECHECS" -eq 0 ]
