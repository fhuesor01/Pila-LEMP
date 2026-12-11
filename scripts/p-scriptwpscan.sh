#!/bin/bash

# este script se ejecuta dos veces desde el vagrantfile, con la variable FASE-->
# "antes" (antes de reforzar la instalacion) y "despues" (despues del refuerzo)
# el resultado se guarda en la carpeta wpscan del proyecto, que esta compartida con el anfitrion (/vagrant)

# cargamos las variables del .env quitandole antes los finales de linea de windows (\r)
# si no existe el .env (por ejemplo nada mas clonar el repo) usamos el .env.example
ENV_F=/vagrant/scripts/.env
[ -f "$ENV_F" ] || ENV_F=/vagrant/scripts/.env.example
# set -a hace que todas las variables que cargamos se exporten solas
set -a
source <(sed 's/\r$//' "$ENV_F")
# desactivamos la importacion de variables
set +a

# set -e hace que el script se pare si falla la instalacion de wpscan
set -e
export DEBIAN_FRONTEND=noninteractive


# instalamos wpscan solo si no esta ya instalado (la segunda vez ya lo esta)-->
# wpscan esta hecho en ruby y se instala como gema, por eso necesitamos
# ruby y ruby-dev, build-essential (compilador para las gemas que lo necesitan),
# libcurl4-openssl-dev (wpscan hace las peticiones con libcurl) y zlib1g-dev y liblzma-dev (para nokogiri)
if ! command -v wpscan >/dev/null; then
    apt-get update
    apt-get install -y ruby ruby-dev build-essential libcurl4-openssl-dev zlib1g-dev liblzma-dev
    # no-document (no instala la documentacion de las gemas, asi tarda menos)
    gem install wpscan --no-document
fi

# actualizamos la base de datos local de wpscan (listas de plugins, temas y ficheros a buscar)
wpscan --update


# si tenemos token de la api lo usamos, asi wpscan nos dice tambien las vulnerabilidades conocidas
if [ -n "${WPSCAN_TOKEN:-}" ]; then
    TOKEN_OPC="--api-token $WPSCAN_TOKEN"
    echo "wpscan--> con token de la api (se listan vulnerabilidades)"
else
    TOKEN_OPC=""
    echo "wpscan--> sin token de la api (no se listan vulnerabilidades)"
fi

# creamos la carpeta si no existe y guardamos la ruta del fichero de resultado
mkdir -p /vagrant/wpscan
SALIDA=/vagrant/wpscan/wpscan-$FASE.txt

# wpscan devuelve un codigo distinto de 0 cuando encuentra vulnerabilidades,
# asi que desactivamos el set -e para que no se pare el aprovisionamiento por eso
set +e
# pasamos wpscan contra nuestro wordpress-->
# url (la misma direccion que desde el anfitrion, por eso nginx escucha tambien en el 8443 de la maquina),
# disable-tls-checks (no comprueba el certificado, ya que es autofirmado y no lo firma ninguna CA),
# clear-cache (borra la cache de wpscan, que guarda las respuestas 10 minutos y en el segundo escaneo
# nos devolveria las del primero, de antes del refuerzo),
# enumerate (que busque) u (usuarios), p (plugins populares), t (temas populares),
# cb (copias de seguridad del wp-config) y dbe (exportaciones de la bd),
# plugins-detection mixed (ademas de mirar el html prueba las rutas de los plugins, para encontrar mas),
# format cli-no-colour (sin colores, para que el fichero se lea bien)
# y con tee lo vemos por pantalla y a la vez lo guardamos en el fichero
wpscan --url "$WP_URL/" --disable-tls-checks --clear-cache \
  --enumerate u,p,t,cb,dbe --plugins-detection mixed \
  --format cli-no-colour $TOKEN_OPC | tee $SALIDA
set -e

echo "resultado de wpscan ($FASE)--> wpscan/wpscan-$FASE.txt"
