// Copie este arquivo para secrets.h e preencha. secrets.h está no .gitignore:
// NUNCA coloque senha real neste arquivo de exemplo nem em outro arquivo versionado.
#pragma once

#define WIFI_SSID        "nome-da-rede"
#define WIFI_SENHA       "senha-da-rede"

// EMQX Cloud > deployment > Overview (Address, porta MQTT over TLS 8883)
#define MQTT_HOST        "ia1661f6.ala.us-east-1.emqxsl.com"
#define MQTT_PORTA       8883
// Usuário só do DISPOSITIVO (não é o mesmo da ponte). Ver contrato MQTT.
#define MQTT_USUARIO     "esp32-g7"
#define MQTT_SENHA       "troque-aqui"
#define MQTT_CLIENT_ID   "g7-esp32-central1"
