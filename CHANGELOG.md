# Changelog

## 0.2.2 - 2027-01-01

- `CoreKitStore`: `ProStore.restorePurchases()` diz como a restauração acabou (`RestoreResult`): a loja confirmou, a pessoa fechou
  o pedido de conta ou a loja não respondeu. Com o `restore()`, que só diz sim ou não, quem desistia lia "confira a internet". O
  `restore()` continua igual. Quem tem um `StoreGateway` próprio lança `StoreSyncCancelled` no `sync()` para dizer que a pessoa
  desistiu. Só do iOS: no Android a Play não pede conta aqui.

## 0.2.1 - 2026-12-29

- `CoreKitPersistence`: `PersistentStore.open` ignorava o `cloudKitDatabase` com `.inMemory`. Num app com o entitlement do iCloud, o
  banco em memória dos testes e das prévias tentava sincronizar pelo CloudKit mesmo com `.none`, e o app caía ao abrir. Agora a
  escolha vale para os três lugares. Quem não passa o parâmetro não muda: continua o `.automatic` do SwiftData. **App que liga o
  iCloud só para guardar arquivos precisa passar `.none`**, senão o SwiftData sincroniza o banco inteiro sozinho. Só do iOS: o Room
  não sincroniza.

## 0.2.0 - 2026-12-29

O Firebase e o Mixpanel são opcionais, desligados por padrão (decisão do dono, 29/12). Até aqui, todo app baixava os dois,
mesmo sem usar: o SwiftPM baixa tudo o que o pacote declara e só escolhe na hora de compilar. Agora cada SDK é um *trait*, e o
que está desligado nem é baixado.

- **Para subir da 0.1:** quem usa o `CoreKitFirebase` acrescenta `traits: [Firebase]` ao CoreKit no `project.yml`; quem usa o
  `CoreKitMixpanel`, `traits: [Mixpanel]`. Quem não usa nenhum dos dois só troca a versão. No código do app nada muda. Quem
  esquecer a linha não compila, e o erro diz o que ligar.
- **Com um `Package.resolved` da 0.1, são dois passos:** primeiro só a versão, e resolva; depois o `traits`, e resolva de novo. De
  uma vez, o Xcode lê a versão que está travada, que não tem traits, e para com "declares no traits". O SDK sai da lista no
  primeiro passo e volta no segundo, na versão mais nova da faixa: confira no fim se ela mudou.
- Pede as ferramentas do Swift 6.1 e, no `project.yml`, o XcodeGen 2.46. Conferido no Xcode 27.
- Um pacote que só usa o `CoreKitArchitecture`, como o das regras de arquitetura de cada app, deixa de baixar os SDKs.
- Os testes daqui rodam com `COREKIT_ALL_TRAITS=1`, que liga os dois. Um SDK novo ganha o trait dele (`ManifestTests`).
- Só do iOS: no CoreKit-Android, cada módulo do Gradle já traz só o que é dele.

## 0.1.33 - 2026-12-28

- `CoreKitReminders`: um lembrete tocava no dia errado, ou nunca, num aparelho com outro calendário. O sistema lê o ano no
  calendário do aparelho: no budista e no hebraico, 2027 já tinha passado; no japonês, virava 4045. Agora o dia do
  `ReminderTime` é sempre o gregoriano, também em `ReminderTime(_:calendar:)`, de onde só o fuso conta, e o lembrete é agendado
  com o mesmo dia no calendário do aparelho. Quem já passava `ReminderTime` num calendário próprio por causa disso volta a
  passar o dia comum. Só do iOS: no Android, `LocalDateTime` é sempre ISO.
- `CoreKitNavigation`: `.holdsLinks(while:)`, para um formulário com algo digitado. `Navigator.open` fecha a folha ou a tela
  cheia que está aberta para mostrar o link, e o que foi digitado ia junto, sem pergunta. Com o modificador, o link que
  fecharia o formulário espera no `heldLink` e abre quando ele fecha, salvo ou não; o que só empilha por cima abre na hora.
  Convive com o `holdLinks(until:)`, a espera que é do app. Quem não usa não muda. Só do iOS: no Android o link abre por cima, e
  o formulário continua na pilha.
- `CoreKitNavigation`: um link que troca de aba fecha também a folha ou a tela cheia da aba que estava à vista. Antes só fechava
  as da aba de destino, e a outra continuava por cima: o link parecia não fazer nada. Muda sozinho em quem usa o
  `Navigator.open`. Só do iOS: no Android a folha é uma entrada da pilha da aba dela.
- `CoreKitReminders`: `ReminderTap(id:category:link:)` público, para o app testar o que faz com um toque. Gêmeo: o do
  CoreKit-Android já é uma `data class`.

## 0.1.32 - 2026-12-28

- `CoreKitFirebase` liga o `FirebaseAnalyticsCore` no lugar do `FirebaseAnalytics`. O módulo é o mesmo e nada muda no código do
  app, mas o produto antigo do Firebase 12 levava junto o `GoogleAppMeasurementIdentitySupport`, que lê o identificador de
  publicidade: a documentação daqui dizia que ele ficava de fora, e não ficava. Sem o pedido de rastreamento (ATT), o iPhone já
  não entregava o número.
- Sai também a medição de conversão do Google Ads no aparelho (`GoogleAdsOnDeviceConversion`), que o produto antigo trazia. Um
  app que anuncia no Google Ads acrescenta o pacote `google-ads-on-device-conversion-ios-sdk` por conta própria.
- No CoreKit-Android nada muda: lá é o app que retira a permissão `AD_ID` do manifesto dele.

## 0.1.31 - 2026-12-26

Backup por arquivo e lembretes, que três apps tinham cada um o seu (decisão do dono, 26/12). Tudo é acréscimo; os apps que
já têm a própria versão mudam quando quiserem, cada um na sua sessão.

- `CoreKitBackup` (módulo novo): `BackupWriter`, `BackupReader`, `BackupManifest`, `BackupEntry`, `BackupLimits`,
  `BackupReadError` e `BackupFileName`. Um zip comum, que o Android lê e grava igual, com as fotos em arquivos (nos apps,
  base64 dentro de um JSON só). Gravado com nome provisório e renomeado inteiro; uma foto que falta não derruba o backup e
  volta na lista do que ficou de fora. O manifesto é a primeira entrada, sem compressão, para um arquivo cortado ainda dizer
  de quem era. O leitor e o gravador de zip são daqui, sobre o `Compression` e o `zlib` do sistema: até 4 GB, conferindo
  soma, tamanho declarado, nomes e repetidos. Lê também o que o Finder e o app Arquivos comprimem de novo.
- `CoreKitReminders` (módulo novo): `ReminderScheduler` (`replaceAll(with:)`, `permission()`, `requestPermission()`),
  `ReminderScheduling`, `Reminder`, `ReminderTime`, `ReminderPermission` e `ReminderTap`. Duas trocas que se cruzam não
  misturam as listas: a segunda espera a primeira.
- `CoreKitTesting`: `RecordingReminderScheduler`.
- Gêmeos no CoreKit-Android 0.1.23. Só do iOS: o limite de 64 pendentes, `requestPermission()` e `ReminderTime`. Só do
  Android: `permissionAnswered` (lá o pedido do sistema é da tela), os canais e o receptor.

## 0.1.30 - 2026-12-20

- `CoreKitAnalytics`: `Analytics.start(engines:policy:distributionProperty:)` grava, assim que os motores ligam, a
  propriedade de usuário `distribution` (`app_store` | `testflight` | `xcode`), lida do `AppTransaction` do StoreKit
  (`production`, `sandbox`, `xcode`). O TestFlight roda o binário da loja, então a política deixa coletar, mas o
  StoreKit dele é o sandbox: renovações aceleradas e compras de teste chegavam à receita como vendas (no ReciboJa, o
  aparelho de um testador fez a receita de novembro parecer seis vezes maior). Marcado, todo relatório o deixa de fora,
  inclusive os eventos automáticos do Firebase (`app_store_subscription_renew`). Sem resposta do StoreKit, a
  propriedade fica como o último lançamento deixou, nunca um chute. O nome é parâmetro (padrão `distribution`); `nil`
  não manda. Com a chave do usuário desligada, espera ela ligar. Novo `Distribution` público.
- O app registra `distribution` no GA4 como dimensão personalizada de **escopo de usuário**.
- Só do iOS por enquanto: o conceito no CoreKit-Android (faixa de teste da Play, compras de testador) fica para a
  avaliação de lá.

## 0.1.29 - 2026-12-04

- `CoreKitAnalytics`: `SessionRecorder` (`start()`/`stop()`) e `NoopSessionRecorder`. A gravação de sessão: o app diz
  quando um trecho merece ser assistido (um cadastro, um checkout), o motor sabe gravar, e as telas nunca veem o SDK.
- `CoreKitMixpanel`: `AnalyticsEngine.mixpanelWithReplay(token:flushInterval:screenEvent:replayOverMobileData:maskAllText:)`
  devolve o motor e o gravador (`MixpanelReplaySetup`). `MPSessionReplay` com `recordingSessionsPercent = 0` (nunca grava
  sozinho); `start()` grava o trecho inteiro, `stop()` para; `wifiOnly = !replayOverMobileData` (padrão: só Wi-Fi).
  `maskAllText` (padrão `true`) cobre todo texto, imagem, web e mapa; `false` deixa o texto fixo aparecer e o app
  esconde o dado da pessoa com `.sessionReplaySensitive()` (por baixo, `mpReplaySensitive(true)`). Sem token, o gravador
  é o `NoopSessionRecorder`; num build que não coleta, ele nunca recebe o SDK. A chave do usuário desligada não grava e
  para o que gravava; religada, espera o próximo `start()`. Todo `identify` e `reset` passa o `distinct_id` que fica
  depois à gravação, que não acompanha o Mixpanel sozinha.
- **Mixpanel Swift 7** (`from: 7.2.0`, era 6.6.1) e `mixpanel-ios-session-replay-package` 2.1.0: o replay 2.x pede o
  `mixpanel-swift-common` 2.x, que só o Mixpanel 7 usa (decisão do dono, 04/12). O app que atualiza o CoreKit leva o
  Mixpanel 7; a API que o CoreKit usa não mudou.
- `CoreKitTesting`: `RecordingSessionRecorder` (as chamadas `start`/`stop` em ordem).
- Gêmeo do CoreKit-Android 0.1.20 (`SessionRecorder`, `MixpanelMonitoring.startWithReplay`, `RecordingSessionRecorder`).
  Só do Android: o `Modifier` do Compose.

## 0.1.28 - 2026-11-29

- `CoreKitNavigation`: uma rota pode devolver um valor a quem a abriu. `Coordinator.navigate(to:type:onResult:)` guarda
  o `onResult` ligado àquela rota (a rota é um valor `Hashable` e não carrega a closure), e a tela aberta chama
  `finish(with:)`, que entrega o valor e fecha a capa, a folha ou o push. Uma folha com host próprio entrega a quem a
  abriu (o coordinator dela sabe quem foi). Entrega uma vez só; fechar sem escolher (arrastar, voltar, link que troca a
  pilha) não chama ninguém e esquece o handler na hora, para a mesma rota aberta de novo nunca chegar ao chamador
  antigo; um valor de outro tipo não é entregue e a tela fica. Antes, um seletor (cliente, item, assinatura, recorte de
  logo) ficava como `.sheet` local com closure, fora da navegação: sem nome de rota para o analytics e o Crashlytics.
  Decisão do dono, 29/11, para o ReciboJa. O CoreKit-Android ganha o gêmeo por conceito numa sessão de lá.

## 0.1.25 - 2026-11-25

- `CoreKitNetwork`: `OfflineNetworkMonitor`, um `NetworkMonitoring` que sempre diz "sem rede", para a flag de debug
  que mostra a tela offline (o simulador não tem modo avião pela linha de comando). Morava copiado no reference-app
  (`OfflineMonitor`). Gêmeo do `OfflineNetworkMonitor` do CoreKit-Android 0.1.18 (decisão do dono, 25/11).
- `CoreKitNavigation`: o comentário do `NavigationDiagnostics` deixa de dizer "só iOS": o CoreKit-Android 0.1.18 tem
  o gêmeo.

## 0.1.24 - 2026-11-23

- Muda o `PagedResource.refresh(_:)`/`loadMore(_:)` e o `KeyedResource.refresh(_:)`: quem espera desiste quando a
  própria Task é cancelada (a tela saiu) e recebe `nil` na hora, como todo cancelamento (nunca é falha). A busca
  segue, grava no cache, e os outros que esperam a mesma busca recebem a resposta dela. Antes a espera era
  `task.value`, que não responde ao cancelamento de quem espera: a tela que saiu ficava presa até o servidor
  responder, e o Homer precisava de um helper próprio para soltar a ViewModel no pop (decisão do dono, 23/11).
  Quem chama e precisa distinguir "cancelado" de "carregou" confere `Task.isCancelled` depois da espera.
- Gêmeo do CoreKit-Android, que já era assim: o `Deferred.outcome()` relança o cancelamento de quem espera e a busca
  roda no escopo do app.

## 0.1.23 - 2026-11-21

- `CoreKitTesting`: `waitUntil` (espera a condição sobre o `eventually` e registra a falha no ponto de chamada quando
  ela não chega: costuma ser a pré-condição de um `release()` ou `cancel()`, e seguir calado trava o teste num portão)
  e `holdsThroughout` (verdadeiro quando a condição valeu em todas as voltas da janela: "isso não acontece", como o
  segundo toque que um `SingleFlight` segura). Moravam copiados nos testes do Homer e do reference-app (decisão do
  dono, 21/11). Um `waitUntil` declarado no próprio app continua valendo: o do módulo local tem precedência.
- Só iOS: no CoreKit-Android, `runTest` e o `MainDispatcherRule` fazem o papel do `eventually`.

## 0.1.22 - 2026-11-20

- `CoreKitNavigation`: uma rota de folha com `presentationDetent` vazio deixa a altura para a tela. O `NavigationHost`
  não põe `presentationDetents` por cima, e a folha que se ajusta ao conteúdo (o `FittedSheet` do Homer) mantém a
  altura dela; antes o conjunto vazio virava altura cheia. O padrão do protocolo continua `[.large]`, então nenhuma
  rota existente muda. Pedido pela folha "Ligar" do Homer, que virou rota (decisão do dono, 20/11).
- Só iOS: o CoreKit-Android não tem esse modificador.

## 0.1.21 - 2026-11-20

- `CoreKitAnalytics`: `AnalyticsClient.setUserProperties(_:)` (propriedades duráveis com o tipo guardado: no Mixpanel
  um `Bool` continua booleano; motor que só aceita texto recebe o texto, `.bool(true)` → `"true"`) e
  `setUserProfile(_:)` (o perfil da pessoa no motor que tem um, o `people.set` do Mixpanel; quem decide o que vai
  nele é o app, decisão do dono, 20/11: o Homer manda nome, e-mail e telefone como o legado já mandava).
  `AnalyticsValue.text`. Os dois têm implementação padrão, então nenhum cliente existente quebra.
- `CoreKitMixpanel`: `registerSuperProperties` e `people.set` com os tipos de cada valor.
- `CoreKitTesting`: o `RecordingAnalyticsClient` guarda `typedUserProperties` e `profiles`.
- Só iOS por enquanto: o gêmeo no CoreKit-Android fica para quando o Homer Android migrar.

## 0.1.20 - 2026-11-19

- `PagedResource`: o `Page` e o `PagedList` ganham `total` (opcional; `Page(items:hasMore:)` continua valendo) e chega
  o `removeItems(_:from:)`: linhas que uma escrita confirmada tirou da lista saem, o total acompanha e a lista se
  completa (a próxima página, se o servidor tem mais; a primeira de novo sob o esqueleto, se esvaziou e o servidor
  ainda tem). Para endpoints offset/limit. Vem do `MyPostsStore` do Homer (QA 26/09: excluir 15 de 162 mostrava
  "nenhuma publicação").
- Muda o `refresh(_:)`: quem juntou uma recarga trocada no meio do caminho (uma escrita, a busca mudou) e cuja
  substituta já terminou recebe o resultado dela, não o silêncio da largada (decisão do dono, 19/11). Antes vinha `nil`.
- Gêmeo do CoreKit-Android 0.1.16.

## 0.1.19 - 2026-11-18

- `KeyedResource.reload(_:)` e `PagedResource.reload(_:)`: o valor (ou as linhas) da chave sai, a busca a caminho é
  largada e a chave é lida de novo sob o esqueleto. É o par barulhento do `invalidate`, que relê com o valor na tela.
  Para app cujas telas sempre leem do zero ao abrir (o Homer, decisão do dono, 18/11). Só acrescenta: nada muda para
  quem não chama. Gêmeo do CoreKit-Android 0.1.15.

## 0.1.18 - 2026-11-18

- `CoreKitNavigation`: saem o `SessionObserver` e o `SessionDestination`. O único usuário era o Homer, que agora tem a
  navegação da sessão dele (`SessionNavigation`) num laço só com os outros efeitos da sessão; um padrão entra no
  CoreKit quando dois apps o repetem. Quebra quem ainda os usa (as branches antigas do Homer): decisão do dono, 18/11.
  A regra do `Navigator.reset()` no logout continua testada em `NavigatorTests`.

## 0.1.17 - 2026-11-18

- Correção do `NavigationHost` com `.hidesOnPush`: um host criado com telas já na pilha (um deep link aberto antes de
  a aba aparecer, como no início a frio de um app com o `Navigator` na raiz) mostrava a barra de abas sobre a tela
  empilhada. Agora a barra começa no estado da pilha (`TabBarRule`), escondida fora da raiz.

## 0.1.16 - 2026-11-18

- `CoreKitNavigation`: `NavigableDestination.opensOnSelectedTab` (falso por padrão). Uma rota sem aba própria que o
  declara abre, pelo `Navigator.open(_:)`, na aba selecionada, e não na pilha de baixo: é a tela que toda aba alcança
  (perfil, ajustes) num app com login, cuja pilha de baixo fica sob a capa da tela principal. Decisão do dono, 18/11.
- `Navigator.open(_:)` agora também espera o turno seguinte depois de trocar de aba, como já fazia ao fechar uma folha:
  a troca e o push no mesmo quadro perdiam o push. Na aba já selecionada, o push continua imediato. Decisão do dono, 18/11.
- Sem gêmeo ainda: o `Navigator` do CoreKit-Android não tem `open` por aba dona (pendência de paridade conhecida).

## 0.1.15 - 2026-11-18

- `CoreKitMixpanel`: `.mixpanel(token:flushInterval:screenEvent:)` recebe o formato do evento de tela
  (`MixpanelScreenEvent`: o nome do evento e a chave do nome da tela). O padrão continua `screen_view` com
  `screen_name`; um app com relatórios num formato antigo (o Homer: `page_viewed` com `name_of_the_page_viewed`) passa o
  dele. Alvo de testes novo, `CoreKitMixpanelTests`. Gêmeo do CoreKit-Android 0.1.14.

## 0.1.14 - 2026-11-17

- Correção do motor de sync: um `sync()` (puxar para atualizar) que entrava numa rodada que só enviava (`pushPending`,
  logo depois de uma gravação local) voltava sem ler. Agora a rodada lê antes de terminar. Mesma correção no CoreKit-Android 0.1.13.

## 0.1.13 - 2026-11-17

- `CoreKitSync` (novo módulo): o sync de um assunto offline-first. `SyncSubject` (o que o app implementa: `pull(since:)`
  devolve um `PullBatch`, de mudanças ou a lista inteira, paginado por `hasMore`; `apply(_:keeping:state:)` grava dados
  e `SyncState` num save só; `push(_:)` devolve `PushOutcome`), `Outbox` e `PendingChange` (a fila, tabela do app, com
  id gerado no aparelho como chave de idempotência e lápide para remoção), `SyncEngine` (um sync por vez, quem chama
  junto espera a mesma rodada; envia antes de ler; uma falha no caminho para a rodada, conta a tentativa e agenda outra
  com `SyncRetry`; uma recusa segura as mudanças seguintes do registro até o app resolver; com `ConflictPolicy`
  `.pendingWins`, o padrão, a leitura não toca no registro com envio esperando, com `.serverWins` o servidor
  substitui e a fila do registro sai; `syncIfStale`, `pushPending`, `follow(connectivity:)`; `SyncStatus` observável;
  `reset()` no logout) e `BackgroundSync` (sobre `BGTaskScheduler`, atrás de `BackgroundScheduling`; confere
  `UIBackgroundModes` `fetch` e `BGTaskSchedulerPermittedIdentifiers` antes de registrar, agenda a próxima a cada
  rodada e cancela a que o sistema toma de volta). Gêmeo do módulo `sync` do CoreKit-Android 0.1.12. O envio só foi
  provado contra dublês: o primeiro app com servidor é o primeiro uso real.

## 0.1.12 - 2026-11-17

- `CoreKit`: blocos de cache para o assunto "online" (o dado é do servidor e só faz sentido com ele), vindos do Homer e
  generalizados: `KeyedResource` (um valor por chave: carga idempotente, quem chama junto espera a mesma busca, a busca
  sobrevive à tela, gravação e fim de sessão descartam a resposta velha), `PagedResource` (listas paginadas, sem
  repetidos, nenhuma próxima página durante um reinício), `Loadable`/`LoadStatus`, `SingleKey`, `CacheRead`,
  `SessionCache` com `values(_:)` e `SessionCaches` (o logout esvazia todos). A falha agora é do app: cada bloco recebe
  `mapError: (any Error) -> Failure?`, e `nil` diz que foi um cancelamento da camada de rede do app, que nunca vira
  falha. Gêmeos dos blocos do `core` do CoreKit-Android 0.1.11.
- Os testes do módulo `CoreKit` passam a usar o `CoreKitTesting` (`eventually`).

## 0.1.11 - 2026-11-17

- `CoreKitAnalytics`: `AnalyticsClient.setUserID(_:)` (quem usa o app, num app com conta; `nil` no logout),
  `setCrashKey(_:forKey:)` e `addBreadcrumb(_:)` (o que vai no próximo relatório de falha). Requisitos com implementação
  vazia por padrão: acréscimo, nada quebra. O hub guarda o último id e o entrega quando os motores começam ou a coleta
  volta a ser ligada, porque o app pode restaurar a sessão antes do `start` ou com a chave desligada. Nunca e-mail, nome
  ou telefone: um id opaco do servidor do app.
- `CoreKitFirebase`: user ID no Analytics e no Crashlytics, chaves e trilha no Crashlytics.
- `CoreKitMixpanel`: `identify` com o id e `reset` no logout. Agora gêmeo do módulo `mixpanel` do CoreKit-Android 0.1.10.
- `CoreKitTesting`: `RecordingAnalyticsClient` registra `userIDs`, `crashKeys` e `breadcrumbs`.

## 0.1.10 - 2026-11-17

Portas abertas pela regra nova (o que um app qualquer precisaria), todas com o comportamento de antes como padrão:

- `CoreKitAnalytics`: `CollectionPolicy` ganhou `init(debugBuildsCollect:debugArgument:automationArguments:)`; antes
  só existia `.storeBuildsOnly`, com os argumentos fixos.
- `CoreKitNavigation`: `NavigationDiagnostics.addObserver(_:)`/`removeObserver(_:)`, para mais de um ouvinte (analytics e
  um crash reporter); `observe(_:)` continua trocando o principal.
- `CoreKitStore`: `ProStore.purchase(_:appAccountToken:)` liga a compra à conta do app (o servidor a recebe nas App Store
  Server Notifications); `StoreGateway` ganhou o requisito com implementação padrão que ignora o token, e o
  `FakeStoreGateway` registra `purchaseAccountTokens`. `ProStore(productOrder:)`: `.byPrice` (padrão) ou `.asPlanned`.
- `CoreKitReview`: `ReviewGate` com chaves padrão (`corekit.review.lastPromptVersion`/`lastPromptDate`) para app novo.
- `CoreKitPersistence`: `PersistentStore.open(…, cloudKitDatabase:)`; `.automatic` (o padrão do SwiftData, que já era o
  usado) sincroniza quando o app tem o iCloud, `.none` nunca, `.private(_:)` nomeia o contêiner.

Correção:

- `CoreKitStore`: assinante no período de carência da cobrança perdia o Pro. Com o "Billing Grace Period" ligado, a Apple
  mantém o direito enquanto tenta cobrar de novo, e o `currentEntitlements` lista a transação com a validade já vencida;
  o resolvedor exigia validade futura. `StoreTransaction.gracePeriodExpirationDate` (lido do status da assinatura só
  quando a validade já passou) e `entitledUntil` entram na regra; o direito lembrado vence no fim da carência.

## 0.1.9 - 2026-11-17

- `CoreKitNetwork` (novo produto): o `NetworkKit` do Homer, generalizado para qualquer app com servidor. Mesmo
  comportamento e os mesmos 174 testes, arrumado antes de entrar: pastas por assunto (`Request/`, `Auth/`, `Retry/`,
  `Connectivity/`, `Logging/`, `Errors/`), `NetworkServiceProtocol` renomeado para `NetworkServing`, comentários em
  inglês. Toda a API pública ficou. O que era fixo virou parâmetro do `NetworkService`, com o valor de antes como padrão:
  `requestTimeout`/`resourceTimeout` (40 e 60 s; o tempo da requisição agora vale também no `URLRequest`, que antes
  ficava sempre em 40), `interceptors` do app (rodam depois da autenticação e antes do log), `logger` do app,
  `redactedHeaders` (o `headerKey` do token é sempre mascarado, qualquer que seja o nome) e `urlRedaction`.
- `URLRedaction` (gêmeo do `UrlRedaction` do CoreKit-Android): o espelho do log de debug no log do sistema leva a URL
  sem query, sem fragmento e sem os trechos de caminho que o app marca como dado digitado.
- Regra nova no `CLAUDE.md`: API pública e pontos de extensão se avaliam pelo que um app qualquer precisaria, não pelo
  que os apps de hoje usam.

## 0.1.8 - 2026-11-17

- `CoreKitAnalytics`: a chave do usuário ("Enviar estatísticas" nos Ajustes), `Analytics.setCollectionEnabled(_:)`,
  vale para todos os motores de uma vez. Chamada antes do `start` com a escolha salva: desligada, nenhum motor é
  configurado e nada sai do aparelho, nem os eventos da abertura; ligada depois, os motores começam ali; desligada com
  os motores rodando, cada um desliga a coleta do seu SDK (Firebase Analytics + Crashlytics, opt-out do Mixpanel) e
  nada mais é repassado; ligada de novo, voltam sem ser configurados outra vez. A política do build continua mandando:
  build de debug nunca coleta. `AnalyticsEngine` ganha `setCollectionEnabled` (padrão: nada) e `AnalyticsClient` o
  requisito `setCollectionEnabled(_:)` com implementação vazia por padrão: acréscimo, nada quebra.
- `CoreKitAnalytics`: `recordError` pelo `Analytics.shared` leva só o domínio e o código do erro; a mensagem e o resto
  do `userInfo` (que podem citar o que o usuário digitou) ficam no aparelho.
- `CoreKitMixpanel`: ao começar, desfaz um opt-out que ficou de uma abertura anterior (o Mixpanel o guarda no
  aparelho), como o Firebase já fazia com a coleta.
- `CoreKitTesting`: `RecordingAnalyticsClient` registra a chave (`collectionChanges`, `collectionEnabled`).

## 0.1.7 - 2026-11-17

- `CoreKitNavigation`: cada destino diz como aparece (`presentation`, novo em `NavigableDestination`: `.push` por
  padrão, ou `.sheet`/`.fullScreenCover`). `Coordinator.navigate(to:)` sem `type` usa o dele, e `Navigator.open(_:)`
  também: um deep link abre o editor como folha, do jeito que o app abre. Um `type` explícito continua valendo.

## 0.1.6 - 2026-11-17

- `CoreKitNavigation`: `Navigator`, a navegação inteira do app num objeto só, gêmeo do `Navigator` do CoreKit-Android.
  Tem a pilha de baixo (`root`: a entrada de um app com login, embaixo da cover das abas) e uma pilha por aba ou seção
  da barra lateral, criada na primeira vez que é pedida. Cada destino diz onde mora (`tab`, novo em
  `NavigableDestination`, `nil` por padrão = pilha de baixo), e `open(_:)` leva um destino, ou uma URL de um
  `DeepLinkDestination` (`init?(url:)`), à pilha certa: troca de aba, a própria aba volta à raiz, a tela que já está no
  topo fica, `replacesStack` troca a pilha, o resto empilha; uma folha aberta na aba fecha antes. `holdLinks(until:)`
  segura os links de aba até o app estar pronto (observa a condição) e `discardHeldLink()` os descarta no fim da
  sessão. `NavigationTab` monta uma aba (host, tag e ícone) e `TabNavigationRoot(navigator)` as abas, com o navigator
  no ambiente. `SessionObserver(navigator:)` zera as abas depois do logout, com a cover já fechada. Tudo acréscimo: o
  `Coordinator`, o `NavigationHost` e o `TabNavigation` avulsos continuam.

## 0.1.5 - 2026-11-17

- `CoreKitTesting`: o `eventually` conta voltas em vez de olhar o relógio. Cada volta cede o main actor uma vez e dorme
  10 ms; o `timeout` compra `timeout / 10 ms` voltas (com o main actor livre, desiste depois de mais ou menos
  `timeout`, como antes). Com o prazo de relógio de 2 s, o teste falhava ao acaso quando as suítes `@MainActor`
  rodavam em paralelo: a espera ficava segundos sem vez no main actor e, quando voltava, o prazo tinha passado, com o
  valor já na fila. Novo parâmetro `ceiling` (30 s por padrão), só como rede de segurança. A assinatura antiga
  continua valendo.

## 0.1.4 - 2026-11-16

- `CoreKit`: `AsyncStream.observing { leitura }`, o valor que a leitura devolve agora e de novo a cada mudança
  observável que ela tocou, descartando repetidos e parando quando quem escuta sai. É o fluxo de valores do padrão de
  arquitetura dos apps: a ViewModel transforma os objetos do banco em valores dentro da leitura, e o store faz cada
  gravação contar lendo o próprio contador ali dentro. Saiu do Minha Micro Área. Só iOS (no Android, o `Flow` do Room
  com `stateInScreen`).
- `CoreKitTesting`: `eventually`, para conferir o que chega à ViewModel pelo fluxo (`#expect(await eventually { ... })`),
  e `ArchitectureCheck`/`ArchitectureRule`, para o teste de arquitetura de cada app (regras por arquivo e padrão,
  pastas proibidas e os nomes dos `@Model` lidos do código). Só iOS por enquanto.

## 0.1.3 - 2026-11-16

- `CoreKit`: `onFirstAppear` assíncrono, para a carga inicial da tela. O `.task { await viewModel.load() }` carregava
  de novo a cada volta à tela; aqui roda uma vez por entrada na pilha. Sair antes de terminar cancela a carga, e a
  próxima aparição roda de novo. Gêmeo do `LaunchedOnce` do CoreKit-Android.

## 0.1.2 - 2026-11-15

- `CoreKit`: `SingleFlight` e `KeyedSingleFlight`, gêmeos dos do CoreKit-Android. A trava fecha antes de qualquer
  `await` e abre quando a ação termina, falha ou é cancelada; `launch` devolve a `Task` (ou `nil` quando o toque foi
  ignorado) e `run` roda na task de quem chama. Os apps tinham cada um o seu `isSaving`/`isRestoring`.
- `CoreKitFirebase`: os parâmetros do `screen_view`, do `purchase` e dos eventos, e a escolha do plist, saem para
  funções puras internas, testadas em `CoreKitFirebaseTests` sem o Firebase configurado. Nada muda na API pública nem
  no que vai para o Firebase.

## 0.1.1 - 2026-11-14

- `CoreKitStore`: `StoreTransaction.priceCents`, o preço cobrado em centavos com o mesmo arredondamento de
  `ProProduct.priceCents` (o Canetto e o MagicPick repetiam a conta).
- `CoreKitPersistence`: `ForcedFailure` ganha `init()` público, para previews da tela de recuperação; o log de falha
  usa o subsystem do app (o bundle id), como o analytics, em vez de "CoreKit".
- `CoreKitMixpanel`: `.mixpanel(token:flushInterval:)`, para um build de homolog rastreado pelo QA.
- `CoreKitTesting`: sai o `FakeEntitlement`, que nenhum app nem teste usava.

## 0.1.0 - 2026-11-13

- `CoreKit`: `onFirstAppear`, `AsyncStream.map`.
- `CoreKitNavigation`: a camada de navegação do Homer, generalizada (`mainTab` só para `SessionDestination`, padrões
  para `isStandalone`/`presentationDetent`/`routeName`, `tint` opcional) e com a regra do CoreKit-Android: empilhar o
  destino que já está no topo não faz nada. `RouteLink` empilha com a aparência do `NavigationLink` e passa pelas
  mesmas regras.
- `CoreKitAnalytics`, `CoreKitFirebase`, `CoreKitMixpanel`: cliente com fan-out para os motores, política de coleta
  gêmea da `CollectionPolicy` do Android, `trackScreen`.
- `CoreKitStore`: `ProStore` sobre StoreKit 2, unindo as correções das cópias do ReciboJa e do Canetto.
- `CoreKitReview`: `ReviewGate` e o ponto de pedido em SwiftUI.
- `CoreKitPersistence`: `PersistentStore.open` saudável/degradado e `locationIsReachable`.
- `CoreKitTesting`: fakes de analytics e de compras.
