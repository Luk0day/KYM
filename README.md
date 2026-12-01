<div align="center">

# KYM — Know Your Maintenance

**Aplicativo de campo para quem faz manutenção em lojas.**
QR Code, checklist, fotos, assinatura e comprovante em PDF — tudo funcionando offline.

[![CI](https://github.com/Luk0day/KYM/actions/workflows/ci.yml/badge.svg)](https://github.com/Luk0day/KYM/actions/workflows/ci.yml)
![Flutter](https://img.shields.io/badge/Flutter-stable-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-%5E3.13-0175C2?logo=dart&logoColor=white)
![Supabase](https://img.shields.io/badge/Supabase-backend-3ECF8E?logo=supabase&logoColor=white)
![SQLite](https://img.shields.io/badge/SQLite-Drift-003B57?logo=sqlite&logoColor=white)
![Plataformas](https://img.shields.io/badge/plataformas-Android%20%7C%20iOS-lightgrey)
![Arquitetura](https://img.shields.io/badge/arquitetura-Clean%20Dart-5B5BD6)
![Status](https://img.shields.io/badge/status-em%20desenvolvimento-F2664D)

</div>

---

## Sumário

- [Sobre o projeto](#sobre-o-projeto)
- [Perfis de usuário](#perfis-de-usuário)
- [Requisitos funcionais](#requisitos-funcionais)
- [Requisitos não funcionais](#requisitos-não-funcionais)
- [Telas](#telas)
- [Tecnologias](#tecnologias)
- [Arquitetura](#arquitetura)
- [Sincronização e conflitos](#sincronização-e-conflitos)
- [Lembretes de manutenção](#lembretes-de-manutenção)
- [Formato do QR Code](#formato-do-qr-code)
- [Como executar](#como-executar)
- [iOS](#ios)
- [Estado atual](#estado-atual)
- [Contexto acadêmico](#contexto-acadêmico)
- [Integrantes](#integrantes)

## Sobre o projeto

O **KYM (Know Your Maintenance)** é um aplicativo de campo para quem faz manutenção em lojas. O técnico lê o QR Code da loja para registrar a chegada, identifica o equipamento pelo QR Code, registra o serviço com checklist e fotos e colhe a assinatura do responsável pela loja. O lojista acompanha e abre chamados pelo próprio equipamento, e o gestor controla a agenda e gera os QR Codes. Tudo funciona **offline** e é sincronizado quando houver conexão.

**Problema.** Redes de varejo mantêm muitos equipamentos espalhados por várias lojas, e o acompanhamento das manutenções costuma depender de planilhas, papel e mensagens soltas. Isso gera atrasos, falta de histórico por equipamento e ausência de comprovação do serviço. Além disso, quem está em campo nem sempre tem internet estável.

**Objetivos**

1. Registrar manutenções em poucos toques, com evidências (fotos, assinatura e data e hora de entrada e saída).
2. Dar acesso ao histórico e à agenda de cada equipamento, mesmo sem internet.
3. Reduzir retrabalho e perda de informação entre campo e gestão.
4. Manter os dados de técnico, gestor e lojista sincronizados em um único banco na nuvem.

**Diferenciais**

- **Chamado pelo QR Code:** o lojista abre um chamado corretivo a partir do equipamento, lendo o QR Code dele.
- **Check-in e check-out por QR Code:** o QR Code da loja registra a chegada e a saída do técnico, mesmo offline.
- **Comprovante em PDF:** serviço com fotos, assinatura, data e hora, para entregar ao lojista.

## Perfis de usuário

| Perfil | Papel no app |
|---|---|
| **Técnico** | Usuário principal. Atende várias lojas: faz check-in, registra o serviço e colhe a assinatura. |
| **Gestor** | Gestor de manutenção ou de operações. Acompanha agenda, histórico e indicadores e gera os QR Codes. |
| **Lojista** | Responsável pela loja: consulta seus equipamentos, abre chamados corretivos e assina a conclusão do serviço. |

## Requisitos funcionais

Legenda: ✅ implementado · 🚧 parcial · ⬜ não iniciado (situação na branch `develop`).

| Código | Descrição | Situação |
|---|---|:---:|
| RF01 | Login com e-mail e senha ou com Google, abrindo a sessão conforme o perfil do usuário | ✅ |
| RF02 | Recuperação de senha por e-mail | ✅ |
| RF03 | Exibir um painel resumido com manutenções pendentes, atrasadas e concluídas, próximas visitas e o estado da sincronização | ✅ |
| RF04 | Listar as lojas com busca e filtro, mostrando a cada perfil apenas as suas | ✅ |
| RF05 | Exibir os dados da loja, o mapa com o endereço e a lista de equipamentos | ✅ |
| RF06 | Exibir informações, status e histórico de manutenção de cada equipamento | ✅ |
| RF07 | Abrir um chamado de manutenção corretiva, com descrição e fotos, a partir do equipamento | ⬜ |
| RF08 | Ler QR Codes com a câmera e tratar o código lido: loja (check-in e check-out) ou equipamento | ✅ |
| RF09 | Registrar o check-in e o check-out do técnico na loja, com data e hora, pela leitura do QR Code da loja | ✅ |
| RF10 | Consultar a agenda de manutenções preventivas e corretivas, com filtros por status e período | ✅ |
| RF11 | Registrar a execução de uma manutenção: checklist, observações e fotos | ✅ |
| RF12 | Coletar a assinatura digital do responsável da loja ao concluir o serviço e gerar o comprovante em PDF | 🚧 |
| RF13 | Gerar e imprimir os QR Codes das lojas e dos equipamentos (somente gestor) | 🚧 |
| RF14 | Funcionar offline para consulta e registro, com sincronização automática ao reconectar | ✅ |
| RF15 | Exibir notificações de manutenções próximas do vencimento | ✅ |
| RF16 | Controlar o acesso por perfil (técnico, gestor e lojista), exibindo apenas o que cada um pode fazer | ✅ |
| RF17 | Gerenciar o perfil e as configurações do usuário, incluindo sincronização, notificações e saída da conta | ✅ |

O que falta em cada 🚧 e ⬜ está em [Pendências](#pendências).

## Requisitos não funcionais

| Requisito | Descrição |
|---|---|
| **Offline** | Dados essenciais (lojas, equipamentos, agenda, ordens em andamento) disponíveis sem internet, com fila de sincronização. |
| **Desempenho** | Listas e consultas a partir do banco local abrem em até 2 segundos. |
| **Segurança** | Comunicação por HTTPS, token de sessão em armazenamento seguro e controle de acesso por perfil. |
| **Acessibilidade** | Bom contraste, fontes que respeitam o tamanho do sistema e áreas de toque adequadas. |
| **Usabilidade** | Fluxos curtos, pensados para uso em pé e com uma mão. |
| **Compatibilidade** | Android e iOS com a mesma base de código Flutter. |
| **Privacidade** | Tratamento de dados pessoais conforme a LGPD. |

## Telas

O aplicativo prevê **12 telas**, cada uma com função própria.

| # | Tela | Responsabilidade | Perfis | Situação |
|---|---|---|---|:---:|
| 1 | Login | Autenticar com e-mail e senha ou Google e abrir a sessão conforme o perfil | Todos | ✅ |
| 2 | Recuperar senha | Pedir o envio do e-mail de redefinição | Todos | ✅ |
| 3 | Painel | Resumir pendentes, atrasadas e concluídas, listar as próximas visitas e mostrar o estado da sincronização | Técnico e gestor | ✅ |
| 4 | Lojas | Listar as lojas, com busca e filtro | Técnico, gestor e lojista (cada um vê só as suas) | ✅ |
| 5 | Detalhes da loja | Mostrar dados e mapa, listar os equipamentos e iniciar o check-in lendo o QR da loja | Técnico, gestor e lojista | ✅ |
| 6 | Detalhes do equipamento | Mostrar informações, status e histórico, e permitir abrir um chamado corretivo | Técnico, gestor e lojista | 🚧 |
| 7 | Leitor de QR Code | Abrir a câmera e tratar o código lido: loja (check-in e check-out) ou equipamento | Técnico e lojista | ✅ |
| 8 | Agenda | Listar manutenções preventivas e corretivas, com filtro por status e período | Técnico e gestor | ✅ |
| 9 | Registro de manutenção | Preencher checklist, observações e fotos e concluir o serviço | Técnico | 🚧 |
| 10 | Assinatura | Coletar a assinatura do responsável da loja e gerar o comprovante em PDF | Técnico (o responsável da loja assina no aparelho dele) | 🚧 |
| 11 | Perfil e configurações | Mostrar os dados do usuário, a sincronização e as notificações, e permitir sair | Todos | ✅ |
| 12 | QR Codes | Gerar e imprimir os QR Codes das lojas e dos equipamentos | Somente gestor | 🚧 |

Além das 12, o app tem as telas de apoio que os fluxos pediram:

- **Cadastro de loja e de equipamento** e **atribuição de técnicos e lojistas** (gestor, B29).
- **Agendar e duplicar preventiva**, numa folha aberta pela agenda e pelo equipamento (gestor, B44).
- **Visita**: confirmação do check-in e do check-out depois de ler o QR da loja (técnico, B33).
- **QR Codes de uma loja**: a loja e os equipamentos dela (gestor, B47).

Pendências por tela: o detalhe do equipamento ainda não abre o chamado corretivo (B34); o registro coleta a assinatura, mas ainda não conclui a ordem (B40); a assinatura ainda não gera o PDF (B41/B42); a tela de QR Codes ainda não imprime (B48).

## Tecnologias

| Tecnologia | Uso |
|---|---|
| **Flutter / Dart** | Aplicativo para Android e iOS com uma única base de código |
| **Supabase** | Autenticação (e-mail e senha e Google), banco PostgreSQL com RLS e armazenamento de fotos |
| **Drift / SQLite** | Banco local e fila de sincronização (outbox) para o uso offline |
| **Flutter Modular** | Modularização por funcionalidade, injeção de dependências e rotas |
| **ChangeNotifier** | Gerenciamento de estado das telas |
| **google_sign_in** | Login com Google integrado ao Supabase Auth |
| **flutter_secure_storage** | Sessão guardada no Keychain (iOS) e no Keystore (Android) |
| **flutter_dotenv** | Configuração por variáveis de ambiente |
| **shared_preferences** | Preferências do usuário (lembretes) |
| **OpenStreetMap / flutter_map** | Mapa da loja |
| **mobile_scanner / qr_flutter** | Leitura e geração de QR Codes |
| **image_picker / path_provider** | Fotos do serviço, guardadas no aparelho até subir |
| **signature** | Quadro da assinatura do responsável |
| **fl_chart** | Gráficos do painel |
| **connectivity_plus** | Detecção de rede para o indicador de sincronização |
| **flutter_local_notifications / timezone** | Lembretes locais de manutenção |
| **permission_handler / package_info_plus** | Abrir as configurações do app e mostrar a versão no Perfil |
| **pdf / printing** | Comprovante em PDF e impressão dos QR Codes *(previsto, B41/B42/B48)* |

## Arquitetura

O projeto segue **Clean Dart**, com as camadas `domain`, `infra`, `external` e `presenter`, organizadas em módulos por funcionalidade. As regras de negócio ficam independentes da interface, do banco e dos serviços externos, o que permite, por exemplo, trocar o Supabase por uma implementação em memória nos testes.

```
lib/
├── main.dart
├── app/                    # núcleo: módulo raiz, tema, config e injeção
│   ├── database/           #   Drift: tabelas, DAOs, migrações, seed do modo fake e limpeza do logout
│   ├── di/                 #   fábricas que escolhem Supabase ou fake
│   ├── storage/            #   sessão e preferências
│   ├── sync/               #   outbox, baixada incremental, conflitos e envio de fotos e assinaturas
│   └── theme/              #   cores, tipografia e tema (Lato)
├── modules/                # cada módulo com domain/, infra/, external/ e presenter/
│   ├── auth/               # login, Google e recuperação de senha
│   ├── home/               # casca com a barra por perfil e as rotas
│   ├── dashboard/          # painel com contadores, próximas visitas e gráficos
│   ├── stores/             # lojas: lista, detalhe com mapa, cadastro e atribuições
│   ├── equipment/          # equipamentos: lista, detalhe, histórico e cadastro
│   ├── agenda/             # agenda com filtros
│   ├── orders/             # registro de manutenção, checklist, assinatura e agendamento
│   ├── photos/             # captura das fotos do serviço
│   ├── scanner/            # leitor de QR Code
│   ├── visits/             # check-in e check-out
│   ├── qr_codes/           # QR Codes das lojas e equipamentos (gestor)
│   ├── technicians/        # técnicos de cada loja
│   ├── sync/               # indicador de sincronização e avisos de conflito
│   ├── reminders/          # lembretes locais
│   └── profile/            # perfil, configurações e saída da conta
└── shared/
    ├── domain/             #   formato dos QR Codes (QrPayload) e utilitários de stream
    └── presenter/          #   componentes base (botão, campo, chip, banner) e navegação

supabase/migrations/        # schema, RLS, triggers de conflito e de execução da ordem
test/                       # testes de unidade, de widget e de fluxo (app inteiro com banco em memória)
```

## Sincronização e conflitos

O app funciona offline: cada alteração é gravada primeiro no banco local (Drift) e entra numa fila (outbox). Com rede, o `SyncService` envia a fila na ordem em que foi criada e depois baixa do Supabase só o que mudou desde a última vez (pelo `updated_at` do servidor). O selo de sincronização no topo das telas mostra se há pendências, falhas ou avisos.

**Fotos tiradas offline** ficam em arquivo no aparelho. Com rede, sobem nesta ordem: a ordem (se for nova), a linha da foto em `photos` e só então o arquivo no bucket privado `order-files`. A política do Storage só aceita o arquivo depois da linha dele. O envio substitui o que houver no mesmo caminho, então repetir depois de uma queda não duplica nada. Os arquivos sobem depois da baixada, então um envio lento ou interrompido não atrasa as novidades do servidor. O prazo de cada arquivo cresce com o tamanho dele. A recusa do servidor segue a mesma espera crescente da fila e passa ao próximo arquivo. Tempo esgotado também, mas só gasta tentativa quando outro arquivo da rodada sobe. Dois tempos esgotados seguidos sem nenhum envio contam como rede parada, e o envio para sem gastar tentativa. Uma recusa que repetir não resolve (arquivo acima do limite do bucket, tipo não aceito) e um arquivo que sumiu do aparelho viram estados finais. Eles saem do indicador e do "Tentar de novo", e o motivo fica guardado na foto. Só JPEG, PNG e WebP são enviados. O arquivo local é apagado quando a ordem está concluída ou cancelada e sincronizada, porque o PDF do relatório usa as fotos do aparelho. Quando a foto é apagada do aparelho (por exemplo, junto com a ordem que sumiu do servidor), o arquivo sai na hora se já estava no Storage. Se não estava, ele é a única cópia da foto e fica 30 dias antes de ser apagado.

Quando o mesmo registro é alterado em dois aparelhos antes de sincronizar, vale esta regra:

1. **Último a gravar vence**, considerando o registro inteiro e o `updated_at` do servidor.
2. **Ordem concluída ou cancelada é final.** Só o gestor altera uma ordem `concluida` ou `cancelada`. Para os outros perfis, o banco recusa a alteração (trigger `guard_closed_order`, erro `KY409`). O app trata essa recusa como conflito: descarta a alteração local, baixa a versão do servidor e avisa o usuário. Não tenta de novo. Reenviar o que já está gravado não é conflito (a resposta do primeiro envio pode ter se perdido), e sem usuário logado (SQL Editor) o trigger não bloqueia.
3. **Ordem fora do alcance também é conflito.** Se o gestor reatribui a ordem a outro técnico ou a apaga, a RLS esconde a linha e o update volta sem linhas. Para `maintenance_orders`, o app trata isso como conflito: avisa o usuário e a baixada completa tira a ordem do aparelho. O que mais estava na fila para essa ordem (outras alterações, fotos) é descartado junto, porque o servidor também o recusaria e, parado na fila, impediria a ordem de sair do aparelho. É a única exceção à regra 4.
4. **O trabalho de campo não se perde.** Checklist, fotos, assinatura e visitas são só inserções de quem está na loja, sem edição concorrente. Numa ordem cancelada pelo gestor enquanto o técnico trabalhava offline, esses registros sobem normalmente, mas a ordem continua cancelada.
5. **Pendência local protege o registro.** Enquanto houver item na fila para um registro, a baixada não sobrescreve a versão local.

**Para quem implementar a conclusão da ordem (B40):** depois que o update com `status = concluida` chega ao servidor, qualquer outro update do técnico nessa ordem é recusado como conflito e descartado. Envie a conclusão junto com os últimos campos da ordem (anotações, datas) num update só, ou deixe a conclusão por último na fila.

O aviso aparece no selo ("1 alteração descartada") e, ao tocar nele, o resumo lista o que foi descartado (por exemplo, "A ordem de Freezer · Loja Centro foi alterada por outra pessoa") até o usuário tocar em **Entendi**. O aviso é de quem fez a alteração: num aparelho compartilhado, outro usuário que entrar não o vê nem o dispensa.

Mesclar campo a campo e escolher manualmente entre versões ficam fora do escopo: a regra do registro inteiro pode descartar um campo alterado por outra pessoa, o que é aceitável para o tamanho do projeto.

**Rascunho do registro.** No registro de manutenção (B36), itens marcados e observações ficam só no banco local enquanto a tela está aberta e vão para a fila ao sair dela. A baixada não sobrescreve esse rascunho.

**Assinatura.** A linha da assinatura vai pela fila, e o PNG sobe depois, com as regras das fotos. Se a linha subir, mas o PNG se perder ou for recusado, o app pede só um novo desenho, com o mesmo nome. O PNG fica guardado com o caminho relativo à pasta de documentos, que no iOS muda de lugar quando o app é atualizado.

**Saída da conta.** O aparelho pode ser compartilhado, então sair apaga o banco local e os arquivos do usuário. Antes, o Perfil conta o que ainda não subiu (fila, fotos, assinaturas e rascunhos) e oferece **Sincronizar e sair**. O que o servidor recusou aparece separado, sem pedir para conferir a conexão. Se a limpeza falhar, ela é refeita na próxima abertura do app.

## Lembretes de manutenção

Os lembretes são notificações **locais**, agendadas no próprio aparelho com o `flutter_local_notifications`. Não há servidor envolvido, então eles aparecem mesmo sem internet.

| Perfil | Lembrete |
| --- | --- |
| Técnico | Às 8h da véspera e às 8h do dia de cada ordem atribuída a ele, com data e ainda não concluída nem cancelada |
| Gestor | Um resumo às 8h nos próximos 7 dias em que houver ordens atrasadas |
| Lojista | Nenhum |

- **Quando reagenda:** ao abrir o app, sempre que as ordens mudam no banco local (depois de cada baixada da sincronização, ou quando uma ordem é concluída offline), ao voltar o app para o primeiro plano e ao mudar a preferência no Perfil. No logout, tudo é cancelado.
- **Horário:** fuso `America/Recife`, com alarmes inexatos. O Android pode atrasar alguns minutos, mas o app não precisa da permissão de alarme exato. Fabricantes com economia de bateria agressiva podem atrasar mais.
- **Permissão:** no Android 13+ e no iOS, o app explica os lembretes no primeiro acesso do técnico ou do gestor e só então mostra o pedido do sistema. Se a permissão for negada, o switch do Perfil mostra "Permissão negada"; religar o switch pede de novo.
- **Toque:** o lembrete de uma ordem abre o detalhe do equipamento (ainda não há tela de detalhe da ordem); o resumo do gestor abre a Agenda.
- **Reinício do aparelho:** o receiver de boot do plugin, declarado no `AndroidManifest.xml`, reagenda os lembretes.
- **Teste manual:** em modo debug, o Perfil tem o botão **Testar lembrete em 10 s**.

## Formato do QR Code

Todo QR Code do KYM carrega um texto curto, sem significado fora do app (não é uma URL, então os leitores comuns não abrem o navegador):

```
kym:1:S:<qr_token>   → loja
kym:1:E:<qr_token>   → equipamento
```

| Parte | Significado |
|---|---|
| `kym` | Identifica o sistema |
| `1` | Versão do formato |
| `S` / `E` | Tipo: loja (*store*) ou equipamento (*equipment*) |
| `<qr_token>` | uuid da coluna `qr_token` (não o `id`), em minúsculas |

Usar o `qr_token` permite invalidar um QR impresso gerando um token novo, sem mudar o registro. O formato não tem assinatura criptográfica: o token só identifica, e quem autoriza o acesso é o servidor (RLS).

`QrPayload` (`lib/shared/domain/qr_payload.dart`, Dart puro) faz `encode()` e `parse(String)`. O `parse` nunca lança e devolve um `QrParseResult`:

| Resultado | Quando | O app deve |
|---|---|---|
| `QrValid` | QR do KYM, de loja ou de equipamento | seguir o fluxo do tipo |
| `QrForeign` | Qualquer outro texto (URL, texto livre, outro sistema) | recusar |
| `QrUnsupportedVersion` | Começa com `kym` e a versão é um número válido diferente de 1 (o resto do texto não é lido) | pedir para atualizar o app |
| `QrMalformed` | Começa com `kym`, mas não dá para interpretar: só `kym` ou `kym:`, versão que não é um número canônico (`kym:a:...`, `kym:01:...`) ou, na versão 1, tipo ou uuid inválidos, ou partes faltando ou sobrando | recusar como QR inválido |

O texto lido é tolerante: espaços (inclusive quebra de linha) e maiúsculas são aceitos, e o token é normalizado para minúsculas. A versão, ao contrário, precisa estar escrita exatamente como no formato (`1`, não `01`).

```dart
switch (QrPayload.parse(textoLido)) {
  case QrValid(:final payload): // payload.type e payload.token
  case QrForeign(): // não é do KYM
  case QrUnsupportedVersion(:final version): // atualize o app (version é texto)
  case QrMalformed(): // QR do KYM inválido
}
```

## Como executar

**Pré-requisitos:** [Flutter](https://docs.flutter.dev/get-started/install) (canal stable, Dart `^3.13.1`), Android Studio ou Xcode, e um dispositivo ou emulador.

**1. Clone e instale as dependências**

```bash
git clone https://github.com/Luk0day/KYM.git
cd KYM
flutter pub get
```

**2. Gere o código do Drift** (os arquivos `*.g.dart` não são versionados)

```bash
dart run build_runner build
```

**3. Configure o ambiente**

```bash
cp .env.example .env
```

| Variável | Descrição |
|---|---|
| `SUPABASE_URL` | URL do projeto no Supabase |
| `SUPABASE_PUBLISHABLE_KEY` | Chave **publicável** (nunca use a `service_role`) |
| `USE_FAKE_AUTH` | `true` usa login em memória, sem Supabase |
| `PASSWORD_RESET_REDIRECT_URL` | Deep link da tela de nova senha; o mesmo valor vai em *Authentication > URL Configuration > Redirect URLs* |
| `GOOGLE_WEB_CLIENT_ID` | Client ID OAuth "Aplicativo da Web"; vazio desativa o login com Google |

> **Sem backend?** Use `USE_FAKE_AUTH=true` e entre com `tecnico@kym.test`, `gestor@kym.test` ou `lojista@kym.test` (senha `kym12345`). O app abre com lojas, equipamentos e ordens de exemplo, e não sincroniza.

**4. (Com Supabase)** Aplique todas as migrações de `supabase/migrations/`, na ordem dos nomes (`supabase db push` faz isso), e habilite o provedor Google em *Authentication > Providers*. As migrações criam as tabelas, as políticas RLS, o bucket privado `order-files` e os triggers que protegem ordens encerradas e a execução da ordem.

**5. Execute**

```bash
flutter run
```

**Testes e análise estática**

```bash
flutter analyze
flutter test
```

O CI roda `flutter analyze` e todos os testes a cada push e PR. A suíte tem mais de 1.600 testes, incluindo fluxos do app inteiro (login, lojas, registro, assinatura, sincronização e saída da conta) com o banco em memória e o Supabase falso.

O login com Google está disponível no Android; em depuração ele depende da keystore de debug compartilhada pelo grupo.

## iOS

O grupo não tem Mac nem conta Apple Developer. Por isso o iOS é verificado só por compilação: o workflow **iOS build** (`.github/workflows/ios.yml`) roda num runner `macos-latest` e executa `flutter build ios --release --no-codesign` a cada push e PR para `develop` e `main` (ou manualmente, em *Actions > iOS build > Run workflow*). O `Runner.app` sem assinatura fica como artefato por 7 dias.

**Configurado**

- Bundle ID `br.edu.ifpe.mobile.kym` e iOS mínimo 15.0 no projeto Xcode.
- `NSCameraUsageDescription` no `Info.plist`, para o leitor de QR Code (`mobile_scanner`) e as fotos do serviço.

**Limitações conhecidas**

| Item | Situação no iOS |
|---|---|
| Instalar em iPhone | Exige conta Apple Developer para assinar; o build do CI não é instalável. |
| Login com Google | Botão oculto no iOS com o Supabase: falta um cliente OAuth iOS (`GIDClientID` e URL scheme reverso no `Info.plist`). No modo fake ele continua. |
| Recuperação de senha por deep link | Não configurada (Associated Domains / URL scheme); fora do escopo. |
| Fotos da galeria | `NSPhotoLibraryUsageDescription` ainda não declarada; necessária só se a galeria for usada (B34/B38). |
| Notificações | O pedido de permissão é feito em tempo de execução, sem chave no `Info.plist`; não testado (B49). |
| `permission_handler` | Usado só para abrir as configurações do app, que não exige macros no `Podfile`. Se for usado para pedir permissões, habilitar as macros `PERMISSION_*` no `Podfile`. |

Nada disso foi testado em aparelho ou simulador: só a compilação é garantida.

## Estado atual

O projeto está **em desenvolvimento**, em 3 sprints de 15 dias (19/10 a 02/12/2026):

| Sprint | Período | Foco |
|---|---|---|
| 1 | 19/10 a 02/11 | Base do app: escopo, Supabase, tema, login (e-mail e Google), recuperação de senha, banco local |
| 2 | 03/11 a 17/11 | Dados e consulta: lojas, equipamentos, agenda, controle por perfil, leitor de QR Code e chamado corretivo |
| 3 | 18/11 a 02/12 | Campo e fechamento: registro de manutenção, assinatura e PDF, QR Codes, sincronização, notificações, painel, perfil e entrega final |

### Pendências

| Issue | O que falta |
|---|---|
| B34 / B35 | Chamado corretivo aberto pelo lojista pelo QR e a triagem pelo gestor (RF07) |
| B37 | Modelos de checklist por tipo de equipamento (hoje o modelo é genérico) |
| B40 | Concluir a ordem: hoje o técnico coleta a assinatura, mas a ordem continua em andamento |
| B41 / B42 | Comprovante em PDF e compartilhamento (RF12) |
| B48 | Exportar os QR Codes para impressão (RF13) |
| B24 / B52 | Teste offline em aparelho real e validação com um técnico ou gestor |
| B53 | APK de release, com keystore própria e SHA-1 cadastrado para o login com Google |

## Contexto acadêmico

Projeto desenvolvido para a disciplina **Programação para Dispositivos Móveis**, do curso superior de tecnologia em **Análise e Desenvolvimento de Sistemas (ADS)** do **Instituto Federal de Pernambuco (IFPE) — Campus Palmares**.

**Professor:** Renan Alves de Morais Rocha.

## Integrantes

- Arianny Raphaelly Paiva Leão
- Lucas Gomes da Silva Lins
- Luiz Eduardo da Silva
- Pedro Guilherme Cordeiro dos Santos
