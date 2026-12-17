# KN06

Der Web+DB-Stack (Apache, PHP, MariaDB) auf der Infrastruktur aus KN04, installiert mit Ansible. Gruppe A: Subnetz `172.31.101.0/24`, Web `172.31.101.10`, DB `172.31.101.20`.

Dateien:

- [main.tf](main.tf): mein Projekt aus KN04, neu mit dem Output `public_ip_intern` und (Teil E) einem EBS-Volume für die DB-Instanz
- [cloud-init-web.yaml](cloud-init-web.yaml), [cloud-init-intern.yaml](cloud-init-intern.yaml): mein Template, bei web ohne `apache2`
- [ansible.cfg](ansible.cfg), [inventory.ini](inventory.ini): Einstellungen und Inventar
- [site.yaml](site.yaml): das Playbook mit zwei Plays
- [group_vars/all.yaml](group_vars/all.yaml): Variablen
- [db.php.j2](db.php.j2): Template für die Testseite
- [broken-playbook-korrigiert.yaml](broken-playbook-korrigiert.yaml): korrigierte Version des KI-Playbooks (D3)

Die Bilder mit dunklem Hintergrund zeigen Befehl und Ausgabe aus dem Terminal. `[...]` markiert eine gekürzte Stelle. Bei den Befehlen auf einer Instanz ist `set -x` eingeschaltet, darum steht vor jeder Ausgabe die Zeile mit `+` und dem Befehl, der sie erzeugt hat.

Im Durchlauf vom 17.12.2026 gab es vier Generationen von Instanzen. Die privaten IPs und die Elastic IP `100.60.10.47` waren immer dieselben.

| Schritt | Web-Instanz | DB-Instanz | öffentliche IP der DB |
|---|---|---|---|
| erstes `tofu apply` | i-026de813f04fa40f7 | i-07e6ef0c735cc5ab4 | 98.80.167.252 |
| nach dem Replace in Teil A (B, C, D1, D3) | i-0a2db433028653244 | i-0113ede8416bc06a3 | 44.200.160.201 |
| nach dem Replace in D2 (danach E) | i-0e625d65d11277fda | i-07dab5f1677e3a6f0 | 13.219.241.120 |
| Handarbeit Teil A, nach einem weiteren Replace | i-05285a1946c64261f | i-0c2890b1259a69792 | 100.31.198.2 |

## Vorbereitung

Das Projekt aus KN04 habe ich nach `KN06/` kopiert und drei Dinge geändert: Im [cloud-init-web.yaml](cloud-init-web.yaml) ist `apache2` gestrichen, die Instanzen heissen im GUI `KN06-Web-A` und `KN06-DB-A`, und die öffentliche IP der DB-Instanz ist ein Output, weil sie ins Inventar muss. Die Adressen im Code sind gleich geblieben (`aws_instance.web`, `aws_instance.intern`).

Damit ist die Arbeit so aufgeteilt:

| Werkzeug | macht hier | warum dieses Werkzeug |
|---|---|---|
| OpenTofu | Subnetz, Security Groups, Instanzen, Elastic IP, EBS-Volume | erstellt und verwaltet Infrastruktur bei AWS, kennt sie über den State |
| cloud-init | Benutzer `csi` mit SSH-Schlüsseln, kein Passwort-Login, `netcat-openbsd` | läuft genau einmal beim ersten Boot, bevor sich jemand anmelden kann. Ohne den Schlüssel käme Ansible gar nicht auf die Instanz |
| Ansible | Apache, PHP, MariaDB, Konfiguration, Testseiten, Dateisystem und Mount | konfiguriert laufende Server über SSH und lässt sich beliebig oft wiederholen |

## A) Kontrastlektion: einmal von Hand

Die Handarbeit habe ich am 17.12.2026 gegen 15:05 Uhr gemacht, nach den Ansible-Teilen. Dafür habe ich beide Instanzen nochmals ersetzt, sie waren also leer (letzte Zeile der Tabelle oben). Jede Instanz in einer eigenen SSH-Session, die Befehle getippt.

Die Befehle aus dem Auftrag, auf der Web-Instanz:

```bash
sudo apt update
sudo apt install -y apache2 php libapache2-mod-php php-mysql
sudo systemctl restart apache2
echo "<?php phpinfo(); ?>" | sudo tee /var/www/html/info.php
```

Auf der DB-Instanz:

```bash
sudo apt update
sudo apt install -y mariadb-server
sudo mysql -u root -e "GRANT ALL ON *.* TO 'admin'@'%' IDENTIFIED BY 'verySecure-2026' WITH GRANT OPTION;"
sudo sed -i 's/127.0.0.1/0.0.0.0/g' /etc/mysql/mariadb.conf.d/50-server.cnf
sudo systemctl restart mariadb
```

Gemessene Zeit für die Handarbeit auf beiden Instanzen: **3 Minuten 49 Sekunden**. Die Uhr lief vom ersten `ssh` bis nach `sudo systemctl restart mariadb`.

Das Passwort sollte zuerst mit einem Ausrufezeichen enden. In der interaktiven Bash startet `!` innerhalb von doppelten Anführungszeichen aber die History-Expansion, der `GRANT`-Befehl wäre mit `event not found` gar nicht ausgeführt worden. Darum ein Passwort ohne `!`.

Danach interaktiv als `admin` eingeloggt, Passwort am Prompt getippt, und die Stempel-Abfrage ausgeführt. Die Instanz läuft in UTC, `14:11:37` ist 15:11:37 Uhr Schweizer Zeit. Bei `benutzer` steht `admin@localhost`, weil die Verbindung lokal über den Socket läuft:

![mysql-Session mit Passwort-Prompt und Stempel-Abfrage](img/01-a-mysql-stempel.png)

`history` auf der Web-Instanz, in derselben Session wie die Befehle:

![history auf der Web-Instanz](img/02-a-history-web.png)

`history` auf der DB-Instanz. Die `SELECT`-Abfrage steht nicht drin, weil sie im mysql-Client getippt wurde und nicht in der Shell:

![history auf der DB-Instanz](img/03-a-history-db.png)

### Was die Pakete machen

| Paket | Zweck |
|---|---|
| `apache2` | Der Webserver. Er nimmt HTTP-Anfragen auf Port 80 an und liefert die Dateien aus `/var/www/html` aus. |
| `php` | Der PHP-Interpreter, der PHP-Skripte ausführt. Das Paket zieht die aktuelle Version nach, auf Ubuntu 26.04 ist das PHP 8.5. |
| `libapache2-mod-php` | Das Apache-Modul, das `.php`-Dateien an PHP übergibt. Ohne es würde Apache den Quelltext von `info.php` ausliefern und nicht ausführen. |
| `php-mysql` | Die PHP-Erweiterung `mysqli`. Mit ihr kann ein PHP-Skript eine Verbindung zu MariaDB aufbauen, `db.php` braucht sie für `new mysqli(...)`. |
| `mariadb-server` | Der Datenbankserver. Er lauscht auf Port 3306 und verwaltet die Datenbanken. |

Der `GRANT`-Befehl legt den Benutzer `admin` mit Passwort an und gibt ihm alle Rechte auf alle Datenbanken und Tabellen (`*.*`). `'admin'@'%'` heisst, dass er sich von jedem Host aus anmelden darf, und `WITH GRANT OPTION`, dass er seine Rechte an andere Benutzer weitergeben kann.

### Warum die Änderung an der `bind-address`?

In `50-server.cnf` steht nach der Installation `bind-address = 127.0.0.1`. MariaDB nimmt damit nur Verbindungen vom eigenen Rechner an. Der Webserver käme zwar durch die Security Group bis zur DB-Instanz, dort hört auf der Adresse `172.31.101.20` aber niemand zu (`Connection refused`). Der `sed`-Befehl ersetzt in der Datei `127.0.0.1` durch `0.0.0.0`, MariaDB lauscht danach auf allen Adressen der Instanz. Die Änderung wirkt erst nach dem Neustart des Dienstes. Offen fürs Internet ist die Datenbank dadurch nicht, das verhindert weiterhin die Security Group.

### Beide Instanzen ersetzt

Mit `-replace` kann man mehrere Adressen angeben, beide Instanzen werden in einem Lauf ersetzt. Das Bild zeigt das Replace vor Teil B, aus ihm stammen die IPs für das Inventar:

![tofu apply -replace für beide Instanzen](img/04-a-replace.png)

Die Elastic IP und die privaten IPs sind gleich geblieben. Die öffentliche IP der DB-Instanz ist neu `44.200.160.201` (vorher `98.80.167.252`). Ein Replace löscht die Root-Disk mit (KN05), von einer Installation von Hand bleibt auf den neuen Instanzen nichts übrig.

## B) Ansible einrichten und Verbindung testen

Ansible läuft bei mir in WSL (Ubuntu). Installiert ist `ansible-core` über pipx. Das ist die schlanke Variante ohne Collections, darum habe ich die drei Collections, die das Playbook braucht, nachinstalliert:

```bash
ansible-galaxy collection install community.mysql ansible.posix community.general
```

Der Schlüssel `christian1.pem` liegt im WSL-Home unter `~/.ssh/` mit den Rechten `400`.

[ansible.cfg](ansible.cfg) legt das Inventar fest und schaltet die Prüfung der Host-Keys ab. In [inventory.ini](inventory.ini) stehen die zwei Gruppen `web` und `db` mit je einem Host. Bei `web` ist es die Elastic IP, bei `db` die öffentliche IP aus dem Output `public_ip_intern`.

![ansible all -m ping: beide Hosts antworten mit pong](img/05-b-ping.png)

`ping` ist hier kein ICMP-Ping. Ansible meldet sich per SSH an, startet auf dem Ziel Python und bekommt `pong` zurück. Der Test zeigt also, dass IP, Benutzer, Schlüssel und Python stimmen.

## C) Der Stack als Playbook

[site.yaml](site.yaml) hat zwei Plays. Das erste läuft auf der Gruppe `db`, das zweite auf `web`.

| Play | Task | Modul |
|---|---|---|
| Datenbank | `mariadb-server` und `python3-pymysql` installieren | `apt` |
| Datenbank | `bind-address` auf `0.0.0.0`, meldet sich beim Handler «MariaDB neustarten» | `lineinfile` |
| Datenbank | Benutzer `admin` anlegen | `ansible.mysql.mysql_user` |
| Webserver | `apache2`, `php`, `libapache2-mod-php`, `php-mysql` installieren | `apt` |
| Webserver | `info.php` schreiben | `copy` mit `content:` |
| Webserver | `db.php` aus [db.php.j2](db.php.j2) erzeugen, meldet sich beim Handler «Apache neustarten» | `template` |

Kein Task braucht `shell`.

Im Auftrag heisst das Modul für den Benutzer `community.mysql.mysql_user`. Die installierte Version 5.0.2 von `community.mysql` leitet ihre Module nur noch an die Collection `ansible.mysql` weiter und gibt bei jedem Lauf eine Deprecation-Warnung aus. Darum steht im Playbook der neue Name `ansible.mysql.mysql_user`, die Parameter sind dieselben. Die violette Warnung im Task «Admin-Benutzer erstellen» kommt von dieser Collection: Sie kündigt an, MariaDB ab Version 6.0.0 nicht mehr zu unterstützen. Mit der jetzigen Version funktioniert das Modul.

Die Variablen stehen in [group_vars/all.yaml](group_vars/all.yaml): `db_host` (`172.31.101.20`), `db_user` (`admin`) und `db_password`. Das DB-Play benutzt Benutzer und Passwort für `mysql_user`, das Template alle drei.

Der erste Lauf auf den leeren Instanzen:

![Erster Playbook-Lauf mit PLAY RECAP](img/06-c-playbook-lauf.png)

Beide Hosts haben `failed=0`. Der Lauf dauerte 1 Minute 29 Sekunden.

### Testfälle

Vor dem Lauf festgelegt:

| Nr. | Test | Erwartet | Resultat |
|---|---|---|---|
| 1 | `http://<Elastic-IP>/` im Browser | Apache-Startseite | ok |
| 2 | `http://<Elastic-IP>/info.php` | PHP-Infoseite | ok, PHP 8.5.4 |
| 3 | `http://<Elastic-IP>/db.php` | Liste der DB-Benutzer, darunter `admin @ %` | ok |
| 4 | vom Laptop aus Port 3306 auf die öffentliche IP der DB-Instanz | Timeout | ok, Timeout nach 10 Sekunden |

In der Adressleiste steht `ec2-100-60-10-47.compute-1.amazonaws.com`. Das ist der öffentliche DNS-Name, den AWS zur Elastic IP `100.60.10.47` vergibt. Die blanke IP kann ich im Browser nicht aufrufen, weil der Webfilter an meinem Standort HTTP auf unbekannte IP-Adressen sperrt (siehe [KN04, Test 1](../KN04/readme.md)).

**Test 1: Apache-Startseite**

![Apache-Startseite](img/07-c-test1-apache.png)

**Test 2: PHP-Infoseite**

![PHP-Infoseite](img/08-c-test2-info.png)

In der Zeile «System» steht der Hostname `ip-172-31-101-10`, die Seite kommt also von meiner Web-Instanz. «Server API: Apache 2 Handler» zeigt, dass PHP über `libapache2-mod-php` in Apache läuft, und unter den geladenen ini-Dateien ist `20-mysqli.ini` aus dem Paket `php-mysql`.

**Test 3: Datenbank-Benutzer**

![db.php zeigt die Benutzer der Datenbank](img/09-c-test3-db.png)

Die Liste kommt aus der Tabelle `mysql.user` auf der DB-Instanz. Der Webserver hat sie über die private IP `172.31.101.20` auf Port 3306 geholt und sich dabei als `admin` angemeldet.

**Test 4: Negativtest auf Port 3306**

![Port 3306 von aussen: Timeout](img/10-c-test4-negativ.png)

Vom Laptop aus läuft der Verbindungsaufbau auf Port 3306 ins Timeout, obwohl MariaDB jetzt auf `0.0.0.0` lauscht. Die zwei Gegenproben darunter zeigen, woran es liegt: Dieselbe IP antwortet auf Port 22, die Instanz ist also erreichbar. Und von der Web-Instanz aus geht 3306 auf die private IP sofort auf. In KN04 kam an dieser Stelle noch `Connection refused`, weil kein Dienst lief. Die Regel «3306 nur von SG-Web» lässt genau den Webserver durch.

### Warum steht in `db_host` die private IP?

Die Regel in SG-Intern-A erlaubt Port 3306 nur für Instanzen, die in SG-Web-A sind. AWS erkennt diese Zugehörigkeit nur bei Verkehr, der innerhalb der VPC von der privaten Adresse des Webservers kommt. Über die öffentliche IP der DB-Instanz würde die Anfrage die VPC verlassen und mit der Elastic IP des Webservers als Absender zurückkommen. Dann passt die Regel nicht mehr, und die Verbindung läuft ins Timeout wie in Test 4. Dazu kommt: Die private IP ist in [main.tf](main.tf) fest vergeben und bleibt bei jedem Replace gleich, die öffentliche ändert sich jedes Mal.

### Wozu dient das `template`-Modul, und warum wäre `copy` falsch?

`template` verarbeitet die Datei zuerst mit Jinja2: Es ersetzt die Platzhalter `{{ db_host }}`, `{{ db_user }}` und `{{ db_password }}` durch die Werte aus [group_vars/all.yaml](group_vars/all.yaml) und kopiert erst das Resultat auf den Server. `copy` überträgt die Datei unverändert. Auf dem Webserver stünde dann wörtlich `$host = "{{ db_host }}";`, und PHP würde versuchen, einen Server mit diesem Namen zu erreichen. Mit dem Template stehen IP, Benutzer und Passwort nur an einer Stelle, und das DB-Play und die Testseite bekommen sicher dieselben Werte.

## D) Idempotenz beweisen und KI-Playbook reparieren

### D1) Der Doppel-Lauf

Das Playbook direkt nochmals ausgeführt, ohne etwas zu ändern:

![Zweiter Lauf: changed=0 auf beiden Hosts](img/11-d1-zweiter-lauf.png)

Alle Tasks melden `ok`, in der `PLAY RECAP` steht bei beiden Hosts `changed=0`. Die Handler kommen in der Ausgabe gar nicht vor (`ok=4` statt `ok=5`). Korrigieren musste ich nichts, das Playbook war beim ersten Versuch idempotent.

Für den Handler-Nachweis habe ich in [db.php.j2](db.php.j2) die Überschrift von «Datenbank-Benutzer» auf «Datenbank-Benutzer (Gruppe A)» geändert und das Playbook ausgeführt:

![Lauf nach der Template-Änderung](img/12-d1-template-lauf.png)

Genau ein Task meldet `changed`: «Datenbank-Testseite aus dem Template erzeugen». Danach läuft der Handler «Apache neustarten». Auf dem DB-Host hat sich nichts geändert (`changed=0`), MariaDB wurde nicht neu gestartet.

Der nächste Lauf ohne Änderung:

![Lauf danach: wieder changed=0](img/13-d1-lauf-danach.png)

Ob Apache wirklich neu gestartet wurde, habe ich nach jedem Lauf mit `systemctl show apache2 -p ActiveEnterTimestamp` auf der Web-Instanz nachgeschaut:

| Zeitpunkt | Apache läuft seit (UTC) |
|---|---|
| vor der Template-Änderung | 13:13:43 |
| nach dem Lauf mit der Änderung | 13:16:11 |
| nach dem Lauf ohne Änderung | 13:16:11 |

Der Neustart lief genau einmal, im Lauf mit dem geänderten Template. Ein Handler wird nur ausgeführt, wenn ein Task mit `notify` auf ihn zeigt und dieser Task `changed` meldet. Im Lauf danach war die Datei auf dem Server schon gleich wie das gerenderte Template, der Task meldete `ok`, und der Handler blieb aus. Als normaler Task am Ende des Plays würde der Neustart bei jedem Lauf passieren, also auch dann, wenn sich nichts geändert hat, und jedes Mal die Verbindungen der Besucher kappen.

### D2) Die Nagelprobe

Beide Instanzen nochmals ersetzt:

![tofu apply -replace für D2](img/14-d2-replace.png)

Die DB-Instanz hat wieder eine neue öffentliche IP, `13.219.241.120` statt `44.200.160.201`. Diese eine Zeile habe ich in [inventory.ini](inventory.ini) angepasst. Bei `web` steht die Elastic IP, die bleibt.

Die neue Web-Instanz ist leer (kein Apache, kein `/var/www`). Dann ein Befehl:

![Playbook auf den leeren Instanzen, mit Zeitmessung](img/15-d2-playbook-zeit.png)

Danach antwortet `db.php` wieder, jetzt mit der Überschrift aus D1:

![db.php nach dem Replace](img/16-d2-db-nach-replace.png)

**Zeitvergleich**

| | Zeit |
|---|---|
| Teil A, von Hand, beide Instanzen | 3 Minuten 49 Sekunden |
| D2, `ansible-playbook site.yaml`, beide Instanzen | 1 Minute 27 Sekunden |

Zum Playbook kommen 61 Sekunden für das Replace und gut 20 Sekunden, bis cloud-init auf den neuen Instanzen fertig ist. Beides braucht es bei der Handarbeit genauso.

Von Hand habe ich gut zweieinhalbmal so lange gebraucht wie das Playbook, und das mit Befehlen, die fertig im Auftrag standen. Der Unterschied von 2 Minuten 22 Sekunden ist bei zwei Servern klein. Entscheidend ist für mich, dass ich beim Playbook nichts tippen muss und mich nicht vertippen kann (bei der Handarbeit hätte schon das Ausrufezeichen im Passwort den Ablauf gestoppt) und dass jeder weitere Aufbau gleich lang dauert und denselben Zustand liefert. Bei zehn Servern wäre es von Hand zehnmal die Arbeit, für Ansible sind es zehn Zeilen mehr im Inventar.

**Hat sich die private IP geändert?**

Nein, `db_host` musste ich nicht anfassen. Die DB-Instanz hat in [main.tf](main.tf) die Zeile `private_ip = "172.31.101.20"`, und OpenTofu vergibt der neuen Instanz wieder genau diese Adresse. Ohne die Zeile würde AWS beim Replace irgendeine freie Adresse aus dem Subnetz zuteilen, und `db_host` wäre nach jedem Replace falsch. Geändert hat sich nur die öffentliche IP der DB-Instanz: Sie kommt aus dem Pool von AWS und geht beim Terminieren zurück. Die öffentliche Adresse des Webservers bleibt, weil sie eine Elastic IP ist und nach dem Replace an die neue Instanz gehängt wird (im Bild oben `aws_eip.web: Modifying...`).

### D3) KI-Review: das Shell-Playbook

Das Playbook [broken-playbook.yaml](https://gitlab.com/ch-tbz-it/Stud/m346/m346/-/blob/main/Kompetenznachweise/KN06/broken-playbook.yaml) aus dem Modul-Repo habe ich zweimal gegen meine Web-Instanz ausgeführt. Der zweite Lauf:

![KI-Playbook, zweiter Lauf: changed=4](img/17-d3-ki-zweiter-lauf.png)

Alle vier Tasks melden wieder `changed`, obwohl auf dem Server schon alles da war. `shell` führt einen Befehl aus und kennt keinen Zielzustand. Ansible kann nicht wissen, ob der Befehl etwas verändert hat, und meldet deshalb immer `changed`. Damit sagt die Ausgabe nichts mehr aus: Ich sehe nicht, ob ein Lauf wirklich etwas am Server geändert hat, und jeder Handler, der an so einem Task hängt, würde bei jedem Lauf ausgelöst.

Die drei Befunde:

| Nr. | Task im KI-Playbook | Problem | Korrektur |
|---|---|---|---|
| 1 | «Paketlisten aktualisieren» und «Apache und PHP installieren» mit `shell: apt-get ...` | Zwei Befehle, die bei jedem Lauf laufen und immer `changed` melden. Ansible prüft nicht, ob die Pakete schon installiert sind. | Ein Task mit dem Modul `apt`: `state: present` installiert nur, was fehlt, `update_cache` mit `cache_valid_time` ersetzt das `apt-get update`. |
| 2 | «Info-Seite erstellen» mit `shell: echo ... > info.php` | Die Datei wird bei jedem Lauf neu geschrieben. Ansible vergleicht den Inhalt nicht, und Rechte und Besitzer sind nirgends festgelegt. Die Anführungszeichen im Befehl gehen durch YAML und durch die Shell, das ist fehleranfällig. | Modul `copy` mit `content:` und `mode:`. Es schreibt nur, wenn sich der Inhalt unterscheidet. |
| 3 | «Apache neu starten» mit `shell: systemctl restart apache2` | Normaler Task am Ende, läuft also bei jedem Lauf. Das ist der Task mit der Downtime: Apache wird jedes Mal neu gestartet, obwohl sich nichts geändert hat. | Handler mit dem Modul `service`, ausgelöst per `notify` vom Paket-Task. |

Die Downtime aus Befund 3 habe ich gemessen. Apache lief nach dem ersten Lauf des KI-Playbooks seit 13:17:16 UTC, nach dem zweiten seit 13:17:36 UTC. Jeder Lauf hat ihn neu gestartet.

Die korrigierte Version ist [broken-playbook-korrigiert.yaml](broken-playbook-korrigiert.yaml). Ihr zweiter Lauf:

![Korrigiertes Playbook, zweiter Lauf: changed=0](img/18-d3-korrigiert-zweiter-lauf.png)

`changed=0`, und Apache lief nach beiden Läufen der korrigierten Version unverändert seit 13:17:36 UTC.

## E) Speicher idempotent einbinden

In [main.tf](main.tf) sind `aws_ebs_volume.daten` (5 GB, gp3) und `aws_volume_attachment.daten` dazugekommen. Die Zone übernimmt das Volume vom Subnetz (`aws_subnet.kn04.availability_zone`), das seit KN04 fest in `us-east-1a` liegt. An der Instanz ist keine Zone gesetzt.

![tofu apply: Volume und Attachment erstellt](img/19-e-apply-volume.png)

Auf der DB-Instanz ist die neue Disk `nvme1n1` (5 GB) zu sehen. `file -s` meldet nur `data`, es ist also noch kein Dateisystem drauf, und in `/etc/fstab` gibt es keinen Eintrag für `/data`:

![lsblk vor dem Playbook-Lauf](img/20-e-lsblk-vorher.png)

Im DB-Play von [site.yaml](site.yaml) sind zwei Tasks dazugekommen:

```yaml
    - name: Dateisystem auf dem Daten-Volume anlegen
      community.general.filesystem:
        fstype: ext4
        dev: /dev/nvme1n1

    - name: Daten-Volume unter /data einhängen
      ansible.posix.mount:
        path: /data
        src: /dev/nvme1n1
        fstype: ext4
        opts: defaults,nofail
        state: mounted
```

`filesystem` und `mount` sind die Module aus dem Auftrag, hier mit dem vollen Namen ihrer Collection. `nofail` habe ich ergänzt, damit die Instanz auch dann bootet, wenn das Volume einmal nicht angehängt ist.

Der erste Lauf formatiert und mountet. Beide Tasks melden `changed`, alles andere ist `ok`:

![Erster Lauf mit den neuen Tasks: changed=2 auf dem DB-Host](img/21-e-erster-lauf.png)

Dann eine Datei auf `/data` angelegt:

![Datei auf /data anlegen](img/22-e-datei-anlegen.png)

Und das Playbook nochmals ausgeführt:

![Zweiter Lauf: changed=0](img/23-e-zweiter-lauf.png)

`changed=0` auf beiden Hosts. Der Task «Dateisystem auf dem Daten-Volume anlegen» meldet `ok`: Das Modul hat das bestehende ext4 erkannt und nicht formatiert. Die Datei ist noch da, und in `/etc/fstab` steht der Eintrag:

![Datei lebt, Volume gemountet, Eintrag in fstab](img/24-e-datei-lebt.png)

Zum fstab-Eintrag noch die Probe: DB-Instanz mit `sudo systemctl reboot` neu gestartet. Nach dem Boot ist `/data` ohne mein Zutun wieder eingehängt. In KN05 musste ich das nach jedem Neustart von Hand machen.

![Nach dem Neustart: /data ist wieder gemountet](img/25-e-nach-reboot.png)

### Warum wäre ein `shell: mkfs...`-Task gefährlich gewesen?

Ein Task mit `shell: mkfs.ext4 /dev/nvme1n1` läuft bei jedem Playbook-Lauf und prüft vorher nichts. Schon der zweite Lauf hätte ein neues, leeres Dateisystem über das bestehende geschrieben, und `wichtig.txt` wäre weg gewesen. Bei einer Datenbank, die ihre Dateien auf `/data` hat, wären das alle Daten. Das Modul `filesystem` schaut zuerst nach, ob auf der Disk schon ein Dateisystem ist, und formatiert nur, wenn keines da ist. Darum kann ich das Playbook beliebig oft laufen lassen, auch nach einem Replace der Instanz, an der das Volume mit den alten Daten wieder hängt.
