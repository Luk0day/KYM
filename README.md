<div align="center">

# KYM: Know Your Maintenance

Um app para quem cuida da manutenção dos equipamentos das lojas.<br>
QR Code, checklist, fotos e assinatura, mesmo sem internet.

[![CI](https://github.com/Luk0day/KYM/actions/workflows/ci.yml/badge.svg)](https://github.com/Luk0day/KYM/actions/workflows/ci.yml)
![Flutter](https://img.shields.io/badge/Flutter-stable-02569B?logo=flutter&logoColor=white)
![Supabase](https://img.shields.io/badge/Supabase-backend-3ECF8E?logo=supabase&logoColor=white)
![Plataformas](https://img.shields.io/badge/plataformas-Android%20%7C%20iOS-lightgrey)
![Status](https://img.shields.io/badge/status-em%20desenvolvimento-F2664D)

**[Detalhes técnicos do projeto →](docs/detalhes.md)**

</div>

## Por que o KYM existe

Redes de varejo têm muitos equipamentos espalhados por várias lojas, como freezers e aparelhos de ar-condicionado. O controle das manutenções costuma viver em planilhas, papel e mensagens soltas. Aí some o histórico, o serviço atrasa e ninguém consegue provar o que foi feito. E quem está em campo nem sempre tem internet.

O KYM junta tudo isso no celular de quem faz o trabalho, e funciona mesmo sem sinal.

## Quem usa

- O **técnico** chega na loja, lê o QR Code da porta para registrar a chegada, faz o serviço com checklist e fotos e colhe a assinatura do responsável.
- O **gestor** acompanha a agenda e os atrasos, cadastra lojas e equipamentos e gera os QR Codes.
- O **lojista** vê os equipamentos da loja dele e abre um chamado lendo o QR Code do equipamento com defeito.

## O que dá para fazer

Entrar com e-mail ou Google, ver o painel do dia, consultar lojas (com mapa), equipamentos e o histórico de cada um, ler QR Codes, registrar a chegada e a saída na loja, preencher o checklist, tirar fotos, colher a assinatura e receber lembretes das manutenções que estão chegando.

Tudo fica salvo no aparelho e sobe para a nuvem quando a conexão volta. Se duas pessoas mexerem na mesma coisa, o app avisa quem perdeu a alteração.

Ainda estamos construindo o chamado aberto pelo lojista, a conclusão da ordem e o comprovante em PDF. A lista completa do que está pronto e do que falta está nos [detalhes do projeto](docs/detalhes.md#requisitos-funcionais).

## Como rodar

Você precisa do [Flutter](https://docs.flutter.dev/get-started/install) no canal stable e de um celular ou emulador.

```bash
git clone https://github.com/Luk0day/KYM.git
cd KYM
flutter pub get
dart run build_runner build
cp .env.example .env
flutter run
```

Para testar sem configurar o Supabase, deixe `USE_FAKE_AUTH=true` no `.env` e entre com `tecnico@kym.test`, `gestor@kym.test` ou `lojista@kym.test`. A senha é `kym12345`. O app abre com lojas, equipamentos e ordens de exemplo.

Para usar o Supabase de verdade, rodar os testes ou entender o iOS, veja [como executar com o backend](docs/detalhes.md#como-executar).

## Quer saber mais?

O arquivo [docs/detalhes.md](docs/detalhes.md) tem tudo o que ficou de fora daqui:

- [requisitos, telas e o que falta em cada uma](docs/detalhes.md#requisitos-funcionais)
- [tecnologias e arquitetura](docs/detalhes.md#tecnologias)
- [como funcionam a sincronização e os conflitos](docs/detalhes.md#sincronização-e-conflitos)
- [lembretes](docs/detalhes.md#lembretes-de-manutenção) e [formato do QR Code](docs/detalhes.md#formato-do-qr-code)
- [iOS](docs/detalhes.md#ios) e [cronograma das sprints](docs/detalhes.md#estado-atual)

## Quem fez

O KYM é um projeto da disciplina Programação para Dispositivos Móveis, do curso de Análise e Desenvolvimento de Sistemas do IFPE, Campus Palmares, com orientação do professor Renan Alves de Morais Rocha.

- Arianny Raphaelly Paiva Leão
- Lucas Gomes da Silva Lins
- Luiz Eduardo da Silva
- Pedro Guilherme Cordeiro dos Santos
