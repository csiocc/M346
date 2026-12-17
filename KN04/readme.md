# KN04

Gruppe A: Subnetz `172.31.101.0/24`, private IP Web `172.31.101.10`, private IP Intern `172.31.101.20`.

Dateien:

- [main.tf](main.tf): Datenquelle, Subnetz, zwei Security Groups, zwei Instanzen, Elastic IP, Outputs
- [cloud-init-web.yaml](cloud-init-web.yaml): Template plus `apache2`
- [cloud-init-intern.yaml](cloud-init-intern.yaml): Template (neu mit `netcat-openbsd`)
- [.gitignore](.gitignore)

Die Bilder mit dunklem Hintergrund zeigen Befehl und Ausgabe aus dem Terminal. `[...]` markiert eine gekürzte Stelle.

## A) Netzwerk verstehen und planen

### Was ist eine VPC, was ist ein Subnetz?

Eine VPC (Virtual Private Cloud) ist mein eigenes, abgetrenntes Netzwerk bei AWS. Andere Kunden sehen es nicht, die Trennung macht AWS. Die VPC hat einen privaten Adressbereich, aus dem alle meine Instanzen ihre private IP bekommen.

Ein Subnetz ist ein Teilbereich dieser VPC. Jede Instanz liegt in genau einem Subnetz und bekommt ihre private IP aus dessen Bereich. Ein Subnetz gehört zu einer Availability Zone. Mit Subnetzen teilt man ein Netz auf, zum Beispiel in einen Bereich für Webserver und einen für Datenbanken.

Die Standard-VPC im Learner Lab hat den CIDR-Block `172.31.0.0/16`. Die ersten 16 Bit (`172.31`) sind fest, das ergibt die Adressen `172.31.0.0` bis `172.31.255.255`, also 65'536 Stück. Vordefiniert sind 6 Subnetze, je eines pro Availability Zone:

![Die sechs Standard-Subnetze im VPC-GUI](img/01-a-subnetze-standard.png)

### Decken die vordefinierten Subnetze den ganzen Range der VPC ab?

Nein. Jedes der sechs Subnetze ist ein `/20`. Bei `/20` sind 12 Bit frei, das sind 4096 Adressen, und der dritte Block springt in 16er-Schritten.

| Subnetz | Adressen |
|---|---|
| 172.31.0.0/20 | 172.31.0.0 bis 172.31.15.255 |
| 172.31.16.0/20 | 172.31.16.0 bis 172.31.31.255 |
| 172.31.32.0/20 | 172.31.32.0 bis 172.31.47.255 |
| 172.31.48.0/20 | 172.31.48.0 bis 172.31.63.255 |
| 172.31.64.0/20 | 172.31.64.0 bis 172.31.79.255 |
| 172.31.80.0/20 | 172.31.80.0 bis 172.31.95.255 |

Zusammen sind das 6 × 4096 = 24'576 von 65'536 Adressen. Belegt ist `172.31.0.0` bis `172.31.95.255`, frei ist alles von `172.31.96.0` bis `172.31.255.255`. Mein Gruppen-Subnetz `172.31.101.0/24` hat den dritten Block 101 und liegt damit im freien Teil. Mit einem tiefen dritten Block, zum Beispiel `172.31.5.0/24`, würde es sich mit dem ersten Standard-Subnetz überschneiden, und AWS würde es mit `InvalidSubnet.Conflict` ablehnen.

### Öffentliche, private und statische IP

Die private IP gilt nur innerhalb der VPC. Über sie reden meine Instanzen untereinander, zum Beispiel der Webserver mit der Datenbank. Aus dem Internet ist sie nicht erreichbar.

Die öffentliche IP ist aus dem Internet erreichbar. AWS teilt sie der Instanz beim Start aus einem gemeinsamen Pool zu. Beim Stoppen geht sie zurück in den Pool, beim nächsten Start bekommt die Instanz eine andere.

Eine statische IP (Elastic IP) ist eine öffentliche IP, die ich für meinen Account reserviere und einer Instanz zuweise. Sie bleibt bei Stop und Start gleich, bis ich sie wieder freigebe. Man braucht sie überall dort, wo eine Adresse fest eingetragen wird: in einem DNS-Eintrag, in einer Konfigurationsdatei, in einer Firewall-Regel bei einem Kunden oder in einem Bookmark. Ohne sie wäre der Webserver nach jedem Neustart unter einer anderen Adresse zu finden.

### Liegen die privaten IPs meiner Gruppe im CIDR des Gruppen-Subnetzes?

Ja. Bei `172.31.101.0/24` sind die ersten 24 Bit fest, also die ersten drei Blöcke `172.31.101`. Frei ist nur der letzte Block, von 0 bis 255. `172.31.101.10` und `172.31.101.20` haben beide die drei festen Blöcke und unterscheiden sich nur im letzten, sie liegen also im Subnetz. Sie treffen auch keine der Adressen, die AWS in jedem Subnetz für sich reserviert (die ersten vier, `.0` bis `.3`, und die letzte, `.255`).

### Netzwerkplan

![Netzwerkplan KN04](img/00-netzwerkplan.png)

Quelle der Zeichnung: [img/00-netzwerkplan.svg](img/00-netzwerkplan.svg). Die IDs und die Elastic IP sind die Werte aus dem Durchlauf vom 10.12.2026, den diese Doku zeigt.

## B) Das Netzwerk als Code

### B1) Subnetz und Datenquelle

In [main.tf](main.tf) liest `data "aws_vpc" "default"` die Standard-VPC aus. Das Subnetz `Sub-KN04-A` entsteht mit `vpc_id = data.aws_vpc.default.id` in dieser VPC. Die Availability Zone habe ich auf `us-east-1a` festgelegt. Ohne diese Angabe wählt AWS die Zone selbst, und in `us-east-1e` gibt es den Typ `t3.micro` nicht.

**Was ist der Unterschied zwischen `data` und `resource`?**

Eine `resource` beschreibt etwas, das OpenTofu selbst erstellt und danach verwaltet: Es legt die Ressource an, ändert sie bei Bedarf und löscht sie beim `destroy`. Ein `data`-Block liest etwas, das schon existiert und nicht mir gehört. OpenTofu fragt bei AWS nach und stellt mir die Attribute zur Verfügung, hier die ID der Standard-VPC. Es erstellt, ändert und löscht dabei nichts. Die VPC ist auch nach dem `destroy` noch da.

Der Vorteil: Die VPC-ID ist in jedem Account anders. Mit der Datenquelle läuft dieselbe `main.tf` in jedem Learner Lab, ohne dass jemand eine ID hineinkopieren muss.

**Was zeigt der Plan für den `data`-Block an?**

![tofu plan: Datenquelle wird gelesen](img/02-b1-plan-data.png)

Ganz oben, vor dem eigentlichen Plan, stehen die Zeilen `data.aws_vpc.default: Reading...` und `Read complete after 1s [id=vpc-0722d59e18286d411]`. Die Datenquelle wird also schon während des Plans gelesen, und die gefundene ID steht da. In der Liste der geplanten Aktionen kommt sie nicht vor, und in der Summe `6 to add` zählt sie nicht mit, weil nichts erstellt wird.

### B2) Zwei Security Groups

| Security Group | Port | Quelle |
|---|---|---|
| SG-Web-A | 22, 80 | `0.0.0.0/0` |
| SG-Intern-A | 22 | `0.0.0.0/0` |
| SG-Intern-A | 3306 | nur SG-Web-A (`security_groups = [aws_security_group.web.id]`) |

Im GUI steht bei der 3306er-Regel als Quelle die ID von SG-Web-A (`sg-0ef3378a8bd8b9070`) und kein IP-Bereich:

![SG-Intern-A im GUI: 3306 nur von SG-Web](img/03-b2-sg-intern-gui.png)

**Warum ist «3306 nur von SG-Web» sicherer als «3306 vom ganzen Subnetz»?**

Mit dem Subnetz als Quelle dürfte jede Instanz mit einer Adresse aus `172.31.101.0/24` auf die Datenbank, auch eine Testinstanz oder ein Server, der gar nichts mit der Datenbank zu tun hat. Wird irgendeine davon gehackt, kommt der Angreifer von dort direkt an Port 3306. Mit SG-Web als Quelle zählt die Rolle und nicht die Adresse: Nur Instanzen, die selbst in SG-Web sind, kommen durch, im Moment ist das genau der Webserver. Kommt später ein zweiter Webserver dazu, hängt man ihn in SG-Web, und die Regel muss nicht angepasst werden.

### B3) Zwei Instanzen mit festen privaten IPs

| | web | intern |
|---|---|---|
| Rolle | Webserver | Datenbankserver in Vorbereitung |
| Name im GUI | KN04-Web-A | KN04-Intern-A |
| AMI, Typ | Ubuntu 26.04, `t3.micro` | Ubuntu 26.04, `t3.micro` |
| Subnetz | Sub-KN04-A | Sub-KN04-A |
| private IP | 172.31.101.10 | 172.31.101.20 |
| Security Group | SG-Web-A | SG-Intern-A |
| cloud-init | [cloud-init-web.yaml](cloud-init-web.yaml) | [cloud-init-intern.yaml](cloud-init-intern.yaml) |

[cloud-init-intern.yaml](cloud-init-intern.yaml) ist mein Template aus KN02, neu mit dem Paket `netcat-openbsd`. [cloud-init-web.yaml](cloud-init-web.yaml) ist eine Kopie davon mit zusätzlich `apache2`.

### B4) Elastic IP und Outputs

`aws_eip.web` reserviert eine Elastic IP und hängt sie an die Web-Instanz. Die Outputs geben die Elastic IP und die beiden privaten IPs aus.

```
tofu init
tofu plan
tofu apply -auto-approve
```

![tofu apply mit Outputs](img/04-b4-apply.png)

Die Reihenfolge ergibt sich aus den Referenzen im Code: zuerst Subnetz und SG-Web, dann SG-Intern (braucht die ID von SG-Web), dann die Instanzen und zuletzt die Elastic IP, weil sie die ID der Web-Instanz braucht.

cloud-init ist auf der Web-Instanz durchgelaufen und hat beide Pakete installiert:

![cloud-init Status und Pakete auf web](img/05-b4-cloud-init-web.png)

### B5) Funktionstests

| Nr. | Test | Erwartet | Resultat |
|---|---|---|---|
| 1 | Webseite des Webservers im Browser | Apache-Startseite | ok |
| 2 | SSH auf die Web-Instanz über die Elastic IP | Login als csi | ok |
| 3 | von web aus `nc -zv 172.31.101.20 22` | Verbindung steht | ok |
| 4 | vom Laptop aus Port 3306 auf die öffentliche IP von intern | Timeout | ok, Timeout nach 10 Sekunden |

**Test 1: Apache-Startseite**

![Apache-Startseite im Browser](img/06-b5-test1-apache.png)

In der Adressleiste steht `ec2-32-200-218-138.compute-1.amazonaws.com`. Das ist der öffentliche DNS-Name, den AWS zur Elastic IP `32.200.218.138` vergibt, er zeigt auf genau diese Adresse:

![DNS-Name zeigt auf die Elastic IP, Apache antwortet mit 200](img/07-b5-test1-curl.png)

Den DNS-Namen habe ich genommen, weil `http://32.200.218.138` aus meinem Netz nicht durchkommt. Die Firewall an meinem Standort (FortiGuard-Webfilter) fängt HTTP-Aufrufe auf blanke IP-Adressen ab, die sie nicht kennt, und zeigt eine Sperrseite:

![Sperrseite des Webfilters bei Aufruf der blanken IP](img/08-b5-test1-webfilter.png)

Mit AWS hat das nichts zu tun. Die Sperre sitzt auf meiner Seite, noch bevor die Anfrage das Internet erreicht. Port 80 und Apache sind in Ordnung, das zeigen der Aufruf über den DNS-Namen und der Status `active` auf der Instanz.

**Test 2: SSH auf die Web-Instanz**

```
ssh -i ~/.ssh/christian1.pem csi@32.200.218.138
```

![SSH auf web](img/09-b5-test2-ssh.png)

Der Hostname `ip-172-31-101-10` und die Ausgabe von `hostname -I` zeigen die feste private IP.

**Test 3: interner Verbindungstest**

Der Befehl läuft auf der Web-Instanz und geht an die private IP von intern:

![nc von web auf die private IP von intern](img/10-b5-test3-nc-intern.png)

**Test 4: Negativtest auf Port 3306**

Die öffentliche IP der Intern-Instanz steht in keinem Output. Ich habe sie im EC2-GUI abgelesen: `44.200.3.119`.

![Instanz-Details intern mit öffentlicher IP](img/12-b5-intern-details.png)

Auf meinem Rechner (WSL) gibt es kein `telnet`, darum habe ich `nc` genommen. Es macht dasselbe, einen TCP-Verbindungsaufbau auf den Port. `-w 10` bricht nach 10 Sekunden ab.

![Negativtest: 3306 läuft ins Timeout](img/11-b5-test4-negativ.png)

Zwei Gegenproben, damit klar ist, woran der Timeout liegt:

- Dieselbe IP antwortet auf Port 22. Die Instanz ist also erreichbar, es ist nicht einfach die falsche Adresse.

![Port 22 auf derselben IP ist offen](img/13-b5-zusatz-22-offen.png)

- Von der Web-Instanz aus kommt auf Port 3306 sofort `Connection refused`. Die Security Group lässt den Webserver also durch, es antwortet nur noch kein Dienst, weil die Datenbank erst in KN06 kommt. `timed out` heisst: Die Security Group verwirft die Pakete. `refused` heisst: Die Pakete kommen an, aber auf dem Port läuft nichts.

![3306 von web aus: refused statt Timeout](img/14-b5-zusatz-3306-von-web.png)

## C) Was bleibt, was ändert?

Ist-Zustand vor dem Stoppen:

![Instanz-Liste vorher, running](img/15-c-vorher-running.png)

Beide Instanzen im GUI gestoppt (Instance state, Stop instance). Im Zustand `Stopped` hat intern keine öffentliche IP mehr, bei web steht die Elastic IP weiterhin:

![Instanz-Liste, stopped](img/16-c-stopped.png)

Beide wieder gestartet (Instance state, Start instance):

![Instanz-Liste nachher, running](img/17-c-nachher-running.png)

| Adresse | vorher | nachher | |
|---|---|---|---|
| private IP web | 172.31.101.10 | 172.31.101.10 | gleich |
| private IP intern | 172.31.101.20 | 172.31.101.20 | gleich |
| Elastic IP web | 32.200.218.138 | 32.200.218.138 | gleich |
| öffentliche IP intern | 44.200.3.119 | 44.204.122.126 | geändert |

Nach dem Neustart ist der Webserver unter derselben Elastic IP per SSH erreichbar, Apache läuft wieder, und intern antwortet unter derselben privaten IP:

![Prüfung nach dem Neustart](img/18-c-nach-neustart.png)

**Warum bleibt die private IP, warum die Elastic IP, und warum ändert die normale öffentliche IP?**

Die private IP gehört zur Netzwerkkarte der Instanz in meinem Subnetz. Diese Netzwerkkarte bleibt auch im gestoppten Zustand bestehen und behält ihre Adresse, bis die Instanz gelöscht wird. Die Elastic IP ist für meinen Account reserviert und der Instanz fest zugewiesen. Sie gehört mir, bis ich sie freigebe, egal ob die Instanz läuft. Die normale öffentliche IP kommt dagegen aus einem gemeinsamen Pool von AWS. Öffentliche IPv4-Adressen sind knapp, darum nimmt AWS sie beim Stoppen zurück und teilt beim nächsten Start irgendeine freie zu.

Beide Instanzen liegen in meinem Subnetz `subnet-0b6bb9ec86408b4de (Sub-KN04-A)`. Bei web sieht man das hier, bei intern im Bild zu Test 4:

![Instanz-Details web mit Subnet ID](img/19-c-web-details-subnet.png)

Aufgeräumt mit `tofu destroy`:

![tofu destroy](img/20-c-destroy.png)

Die Elastic IP ist freigegeben, unter Elastic IPs ist keine mehr reserviert:

![Elastic IPs im GUI leer](img/21-c-elastic-ips-leer.png)
