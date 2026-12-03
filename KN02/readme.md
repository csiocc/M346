# KN02

Dateien: [cloud-init-kn01.yaml](cloud-init-kn01.yaml) (AWS-Version), [cloud-init-template.yaml](cloud-init-template.yaml)

## A) Learner Lab

- Learner Lab gestartet, Kreis grün, Budget sichtbar

![Learner Lab gestartet](img/01-learnerlab.png)

- EC2 in der AWS-Konsole, Benutzername rechts oben

![EC2 Übersicht](img/02-ec2.png)

## B) SSH-Schlüssel, Zwei-Schlüssel-Experiment

Schlüssel adden
```
mv /mnt/c/Users/csi_local/Downloads/christian{1,2}.pem ~/.ssh/ && chmod 400 ~/.ssh/christian{1,2}.pem
```
### B1) Instanz mit Schlüsselpaar

- zwei Key Pairs erstellt: christian1 und christian2 (RSA, .pem)
- Instanz KN02 mit Ubuntu 26.04, t3.micro, Key Pair christian1
- die .pem-Dateien liegen in `~/.ssh/`, Rechte mit `chmod 400` eingeschränkt

![Instanz-Details B](img/03-instanz-b.png)

Eckdaten der Instanz (geprüft mit `lsblk; free -h; nproc; lsb_release -d`):

- Disk: 8 GiB
- Betriebssystem: Ubuntu 26.04.1 LTS
- RAM: 1 GiB (nutzbar 908 MiB)
- CPUs: 2 vCPU

### B2) Experiment

- Login mit dem ersten Schlüssel funktioniert

```
ssh -i ~/.ssh/christian1.pem ubuntu@35.175.199.190
```

![SSH mit christian1](img/04-ssh-key1-ok.png)

- Login mit dem zweiten Schlüssel wird abgelehnt

```
ssh -i ~/.ssh/christian2.pem ubuntu@35.175.199.190
```

![SSH mit christian2 abgelehnt](img/05-ssh-key2-denied.png)

- Public Keys aus den privaten Schlüsseln extrahiert

```
ssh-keygen -y -f ~/.ssh/christian1.pem > ~/.ssh/christian1.pub
ssh-keygen -y -f ~/.ssh/christian2.pem > ~/.ssh/christian2.pub
```

- Vergleich: extrahierter Public Key und `authorized_keys` auf dem Server

```
cat ~/.ssh/christian1.pub
ssh -i ~/.ssh/christian1.pem ubuntu@35.175.199.190 'cat ~/.ssh/authorized_keys'
diff <(awk '{print $2}' ~/.ssh/christian1.pub) <(ssh -i ~/.ssh/christian1.pem ubuntu@35.175.199.190 'cat ~/.ssh/authorized_keys' | awk '{print $2}') && echo identisch
```

![Vergleich Public Key und authorized_keys](img/06-vergleich-pubkey.png)

Der extrahierte Public Key von christian1 ist derselbe wie der Eintrag in `authorized_keys`, auf dem Server hängt nur noch der Name des Key Pairs als Kommentar dahinter. AWS trägt beim ersten Boot den öffentlichen Teil des Key Pairs, das ich beim Erstellen der Instanz gewählt habe, beim Benutzer ubuntu ein. christian2 habe ich nicht gewählt, sein Public Key liegt deshalb nicht auf dem Server und der Login wird abgelehnt.

## C) Instanz mit cloud-init und Template

### C1) cloud-init mit SSH-Schlüssel

- [cloud-init-kn01.yaml](cloud-init-kn01.yaml) aus KN01 übernommen und beim Benutzer csi den Public Key von christian1 ergänzt (`ssh_authorized_keys`)
- neue Instanz mit Ubuntu 26.04, t3.micro, Key Pair christian2, YAML im Feld User data

![Instanz-Details C](img/07-instanz-c.png)

Testfälle:

| Benutzer | Schlüssel | Woher kommt der Schlüssel | Erwartet |
|---|---|---|---|
| ubuntu | christian2 | im GUI gewählt | Login funktioniert |
| csi | christian1 | cloud-init | Login funktioniert |
| csi | christian2 | nirgends für csi hinterlegt | Login abgelehnt |

- ubuntu mit christian2

```
ssh -i ~/.ssh/christian2.pem ubuntu@98.88.73.89
```

![ubuntu mit christian2](img/08-ssh-ubuntu-key2-ok.png)

- csi mit christian1

```
ssh -i ~/.ssh/christian1.pem csi@98.88.73.89
```

![csi mit christian1](img/09-ssh-csi-key1-ok.png)

- csi mit christian2

```
ssh -i ~/.ssh/christian2.pem csi@98.88.73.89
```

![csi mit christian2 abgelehnt](img/10-ssh-csi-key2-denied.png)

Die beiden Mechanismen kommen sich nicht in die Quere: Der Schlüssel aus dem GUI gilt nur für ubuntu, der aus cloud-init nur für csi.

### C2) Nachweise in der Instanz

- Erweiterung aus KN01 ist auch in AWS vorhanden

```
dpkg -s cowsay | grep Status
cowsay "KN02 auf AWS"
```

![KN01-Erweiterung in AWS](img/11-erweiterung.png)

- cloud-init-Log, gleicher Pfad wie lokal in KN01

```
sudo head -n 40 /var/log/cloud-init-output.log
```

![cloud-init-Log](img/12-cloud-init-log.png)

### C3) Template

[cloud-init-template.yaml](cloud-init-template.yaml) enthält meinen Benutzer csi mit zwei Public Keys: christian1 und den der Lehrperson. Die Lehrperson meldet sich also als `csi@<IP>` an.

Die drei zusätzlichen Konfigurationen:

- `ssh_pwauth: false` schaltet den Login mit Passwort ab. Es geht nur noch mit Schlüssel, Brute-Force auf Passwörter läuft ins Leere.
- `disable_root: true` verhindert den direkten SSH-Login als root. Root-Rechte gibt es nur über sudo von einem normalen Benutzer aus.
- `package_update: true` aktualisiert beim ersten Boot die Paketlisten (apt update), damit `packages` die aktuellen Versionen findet.

### Reflexion

Die gleiche Datei hat lokal in Multipass und in AWS das gleiche Ergebnis geliefert: derselbe Benutzer, dieselben Pakete, dieselbe Datei. cloud-init ist auf den Ubuntu-Images in beiden Umgebungen vorinstalliert und liest dieselbe YAML-Datei, die Konfiguration hängt also nicht am Anbieter. Ergänzt habe ich für AWS nur den SSH-Schlüssel, weil ich dort nicht mehr über `multipass shell` in die VM komme. Die Datei liegt als Text im Repo, ist versioniert und lässt sich beliebig oft gleich wiederholen. Klicks im GUI gehören zur Oberfläche eines einzelnen Anbieters, die AWS-Konsole gibt es bei Multipass oder Azure nicht, und Klicks kann man weder versionieren noch automatisch nochmals ausführen.
