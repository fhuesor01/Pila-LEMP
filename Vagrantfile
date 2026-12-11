# -*- mode: ruby -*-
# vi: set ft=ruby :

# --- maquina
# nombre de la maquina (hostname y nombre en virtualbox)
NOMBRE = "lempfeli"

# --- puertos
# puerto del anfitrion que redirigimos al 80 (http) de la maquina
P_HTTP  = 8080
# puerto del anfitrion que redirigimos al 443 (https) de la maquina
# (si se cambia, hay que cambiar tambien WP_URL en scripts/.env)
P_HTTPS = 8443

# el token de la api de wpscan se lee de la variable de entorno, para asi no comprometer nuestro token
# (si no lo exportamos, wpscan se pasa igual pero sin la base de datos de vulnerabilidades)
WPSCAN_TOKEN = ENV.fetch("WPSCAN_TOKEN", "")

# el resto de variables (bd, usuarios, contraseñas, nombre del sitio...) estan en scripts/.env
# (si no existe, los scripts usan scripts/.env.example, para que funcione nada mas clonar)

Vagrant.configure("2") do |config|

  # box oficial de Debian 12 (Bookworm)
  config.vm.box = "debian/bookworm64"

  config.vm.define NOMBRE do |lemp|
    # con esta linea estamos identificando el nombre de la maquina
    lemp.vm.hostname = NOMBRE

    # reenvio de puertos del 8080 de nuestro host al 80 para http y reenvio del 8443 de nuestro host al 443 para https
    lemp.vm.network "forwarded_port", guest: 80,  host: P_HTTP
    lemp.vm.network "forwarded_port", guest: 443, host: P_HTTPS

    # aqui estamos especificando a Vbox, las caracteristicas de la maquina-->
    # nombre, RAM y CPUs
    lemp.vm.provider "virtualbox" do |vb|
      vb.name   = NOMBRE
      vb.memory = 2048
      vb.cpus   = 2
    end

    # los aprovisionamientos se ejecutan en el orden en que estan escritos-->
    # 1- pila LEMP (nginx, php-fpm y mariadb)
    lemp.vm.provision "shell", name: "lemp", path: "scripts/p-scriptlemp.sh"

    # 2- instalacion y configuracion de wordpress con wp-cli
    lemp.vm.provision "shell", name: "wordpress", path: "scripts/p-scriptwordpress.sh"

    # 3- certificado autofirmado y sitio https con http/2
    lemp.vm.provision "shell", name: "https", path: "scripts/p-scripthttps.sh"

    # 4- primer escaneo con wpscan, antes de reforzar la instalacion
    # (el mismo script sirve para los dos escaneos, con la variable FASE indicamos que escaneo es)
    lemp.vm.provision "shell", name: "wpscan-antes", path: "scripts/p-scriptwpscan.sh", env: {
      "FASE"         => "antes",
      "WPSCAN_TOKEN" => WPSCAN_TOKEN
    }

    # 5- refuerzo de la seguridad de wordpress, nginx y php
    lemp.vm.provision "shell", name: "seguridad", path: "scripts/p-scriptseguridad.sh"

    # 6- segundo escaneo con wpscan, despues del refuerzo
    lemp.vm.provision "shell", name: "wpscan-despues", path: "scripts/p-scriptwpscan.sh", env: {
      "FASE"         => "despues",
      "WPSCAN_TOKEN" => WPSCAN_TOKEN
    }
  end
end
