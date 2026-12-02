// Copie este arquivo para secrets.h e preencha. secrets.h está no .gitignore:
// NUNCA coloque senha real neste arquivo de exemplo nem em outro arquivo versionado.
#pragma once

#define WIFI_SSID        "nome-da-rede"
#define WIFI_SENHA       "senha-da-rede"

// HiveMQ Cloud > Overview > Connection details (host do cluster, porta TLS 8883)
#define MQTT_HOST        "xxxxxxxxxxxxxxxx.s1.eu.hivemq.cloud"
#define MQTT_PORTA       8883
// Usuário só do DISPOSITIVO (não é o mesmo da ponte). Ver contrato MQTT.
#define MQTT_USUARIO     "esp32-g7"
#define MQTT_SENHA       "troque-aqui"
#define MQTT_CLIENT_ID   "g7-esp32-central1"
