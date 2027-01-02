# CoreKit

Base não visual dos apps iOS do Rômulo: as peças que os apps copiavam um do outro (analytics e setup do Firebase, a
loja do StoreKit 2, o pedido de avaliação, o banco que não abre, a navegação do Homer) e cujas cópias já tinham
divergido. Gêmeo por conceito do [CoreKit-Android](https://github.com/Romulomga/CoreKit-Android); o par visual é o
[DSKit](https://github.com/Romulomga/DSKit).

## Módulos

Cada módulo é uma biblioteca do pacote, e o app só compila as que importa. Os SDKs de fora são partes opcionais
(*traits*), desligadas por padrão: `Firebase`, para o `CoreKitFirebase`, e `Mixpanel`, para o `CoreKitMixpanel`. O app liga
as que usa, e as outras nem são baixadas.

- `CoreKit`: `onFirstAppear` (também assíncrono: a carga inicial da tela roda uma vez por entrada na pilha, e de
  novo só se foi cancelada), `AsyncStream.map`, `SingleFlight`/`KeyedSingleFlight` (a ação que grava, envia ou
  exclui roda uma vez por vez; o segundo toque, dado enquanto a primeira ainda roda, é ignorado),
  `AsyncStream.observing` (o valor que uma leitura devolve agora e de novo a cada mudança observável que ela tocou,
  sem repetidos: a tela recebe os dados do banco por valor, nunca o objeto do SwiftData),
  e os blocos de cache de dado do servidor (`KeyedResource`, `PagedResource`, `SessionCache`, `SessionCaches`, com
  `Loadable`/`LoadStatus`).
- `CoreKitNavigation`: `Coordinator` (push, sheet, tela cheia; empilhar o destino que já está no topo não faz nada; uma
  rota devolve um valor a quem a abriu com `navigate(to:onResult:)` e `finish(with:)`),
  `NavigationHost`, `RouteLink` (linha com o chevron nativo que passa pelas regras do coordinator),
  `Navigator` (a navegação inteira: a pilha de baixo e uma pilha por aba ou seção, criada sob demanda; `open` leva um
  destino ou uma URL à pilha certa, segura links até o app estar pronto) com `NavigationTab`,
  `.holdsLinks(while:)` (o formulário com algo digitado segura o link que o fecharia, até fechar),
  `TabNavigation`/`TabNavigationRoot`, `ReloadNotifier`/`onReload`, `NavigationDiagnostics`.
- `CoreKitAnalytics`: `Analytics.start(engines:policy:distributionProperty:)` (com os motores ligados, grava a
  propriedade de usuário `distribution`: `app_store`, `testflight` ou `xcode`, para tirar o sandbox do TestFlight da
  receita; `nil` não manda), `Distribution`, `Analytics.shared` (repassa a todos os motores),
  `Analytics.setCollectionEnabled(_:)` (a chave "Enviar estatísticas" do usuário, todos os motores de uma vez),
  `AnalyticsClient` (com `setUserID` para app com conta, `setUserProperties` com tipo e `setUserProfile` para o perfil do Mixpanel, `setCrashKey` e `addBreadcrumb` para o relatório de falha;
  nunca e-mail, nome nem o que o usuário digitou), `AnalyticsValue`, `CollectionPolicy.storeBuildsOnly` (debug nunca coleta, salvo com
  `--analytics-debug`; `--uitests` nunca), `trackScreen`. Erro registrado leva só domínio e código, nunca a mensagem.
  `SessionRecorder` e `NoopSessionRecorder` (gravação de sessão; o motor que grava é o do Mixpanel).
- `CoreKitFirebase`: motor `.firebase(options:)`, Analytics + Crashlytics sem IDFA (`FirebaseAnalyticsCore`; a medição de
  conversão do Google Ads também fica de fora, e o app que anuncia lá acrescenta o pacote dela). Não configura o Firebase de novo
  se o app já configurou. Pede o trait `Firebase`.
- `CoreKitMixpanel`: motor `.mixpanel(token:)` (gêmeo do módulo `mixpanel` do CoreKit-Android). Pede o trait `Mixpanel`.
  Gravação de sessão (0.1.29): `.mixpanelWithReplay(token:replayOverMobileData:maskAllText:)` devolve o motor e um
  `SessionRecorder` (`start()`/`stop()`) que o app chama só no trecho que quer assistir. Nunca grava sozinho, segue a
  política, a chave do usuário (desligada, nada grava; desligar no meio para; religar espera o próximo `start()`) e a
  identidade do Mixpanel. `maskAllText: false` mostra o texto fixo da tela; o dado da pessoa leva
  `.sessionReplaySensitive()`, para o app nunca importar o SDK. Mixpanel Swift 7 e o pacote de replay 2.x.
- `CoreKitStore`: `ProStore` (StoreKit 2) com `EntitlementState` (`unknown`/`free`/`pro`), o último direito
  confirmado guardado em `EntitlementMemory`, catálogo com falha parcial, `restorePurchases` que diz se a loja confirmou, se a pessoa desistiu ou se a loja não respondeu.
- `CoreKitReview`: `ReviewGate` (uma vez por versão, intervalo opcional) e `reviewRequest(for:gate:)`.
- `CoreKitPersistence`: `PersistentStore.open` devolve `.healthy` ou `.degraded`, nunca derruba o launch e nunca
  apaga o arquivo; `locationIsReachable` para o "Verificar de novo".
- `CoreKitNetwork`: cliente HTTP sobre `URLSession` (`NetworkService`, e o protocolo `NetworkServing` para o dublê
  nos testes do app): JSON na ida e na volta, token em cada requisição que precisa (`TokenProvider`, `AuthPolicy`,
  renovação única num 401 dividida por todas as requisições que bateram nele, `TokenRefresher`), leitura repetida com
  espera crescente (`RetryPolicy`; mutação nunca é reenviada), nada sai sem rede (`NetworkMonitor`), e um log que
  nunca grava credencial onde ela sobrevive à sessão (cabeçalhos mascarados, `URLRedaction`). Tudo o que um app pode
  querer escolher é parâmetro: tempos limite, cabeçalho do token, interceptadores próprios (`NetworkInterceptor`),
  logger próprio (`NetworkLogger`), cabeçalhos e trechos de URL mascarados.
- `CoreKitSync`: o assunto guardado no banco do aparelho e sincronizado com um servidor (offline-first). O app
  implementa o `SyncSubject` (`pull` desde o cursor, `apply` que grava dados e cursor num save só, `push`) e a fila
  (`Outbox`, tabela do app, gravada na mesma transação do registro); o `SyncEngine` dá as regras: um sync por vez,
  envio antes da leitura, da mais antiga para a mais nova, reenvio com o mesmo id e espera crescente (`SyncRetry`),
  recusa que segura as mudanças seguintes do registro, leitura que não pisa em envio pendente (`ConflictPolicy`), o
  estado para a tela (`SyncStatus`) e `reset()` no logout. `BackgroundSync` registra o segundo plano só quando o
  `Info.plist` tem as duas chaves (sem elas, registrar derrubaria o app).
- `CoreKitBackup`: o arquivo de backup, sem conhecer os dados do app: um zip comum com um `BackupManifest` (formato,
  versão, data), que uma plataforma grava e a outra lê. `BackupWriter` grava inteiro ou não grava, e diz que arquivo ficou
  de fora; `BackupReader` lê de uma cópia própria, confere tudo e separa "não é um backup", "é de uma versão mais nova" e
  "está danificado" (`BackupReadError`), inclusive num arquivo cortado no caminho; `BackupLimits` e `BackupFileName`. O
  leitor de zip é daqui (o iOS não tem um público), sem dependência nova. O que vai dentro, e como somar ao que já existe,
  é do app.
- `CoreKitReminders`: notificações locais a partir de uma lista só: o app entrega todo lembrete que quer
  (`ReminderScheduler.replaceAll(with:)`), e nada do antigo sobra. Agenda os 60 mais próximos (o sistema guarda 64 e
  descarta o resto calado), em hora de parede (`ReminderTime`, com o dia no calendário gregoriano seja qual for o do
  aparelho); `ReminderPermission` e `ReminderTap` (o que a pessoa tocou, que o app também monta nos testes dele).
- `CoreKitTesting`: `RecordingAnalyticsClient`, `RecordingReminderScheduler`, `FakeStoreGateway`, `FakeEntitlementMemory`, `eventually` (espera,
  sem travar o main actor, o que chega à ViewModel por um fluxo; o prazo conta voltas do main actor, não o relógio,
  para não estourar quando as suítes rodam em paralelo), `waitUntil` (espera e falha no lugar quando não chega) e
  `holdsThroughout` (para "isso não acontece"), sobre o `eventually`, e reexporta o `CoreKitArchitecture`.
- `CoreKitArchitecture` (iOS e macOS, só `Foundation`, desde a 0.1.26): `ArchitectureCheck`/`ArchitectureRule`, um
  teste que lê o código do app e aponta arquivo e linha que fogem da arquitetura (objeto do banco numa View, pasta
  `Views/`). Roda também num pacote de macOS do app (`swift test`, sem compilar o app), para caber num hook de poucos
  segundos. Quem importa o `CoreKitTesting` continua vendo os dois tipos.

Só no iOS: `ReloadNotifier`, `NavigationDiagnostics`, a rota que devolve resultado (`finish(with:)`, até o gêmeo do CoreKit-Android), a barra de abas
escondida no push, a
validade da assinatura dentro de `EntitlementKind`, `AsyncStream.observing` (no Android, o `Flow` do Room mapeado
para o estado da tela com `stateInScreen`), `eventually`, `waitUntil` e `holdsThroughout` (no Android, `runTest` e o `MainDispatcherRule`) e
`ArchitectureCheck` (entra no CoreKit-Android quando houver um app Android no mesmo padrão).

## Uso num app

```yaml
# project.yml (XcodeGen)
options:
  minimumXcodeGenVersion: 2.46.0   # o primeiro que conhece `traits`: um mais antigo passa pela linha sem avisar

packages:
  CoreKit:
    url: https://github.com/Romulomga/CoreKit
    minorVersion: 0.2.0
    traits: [Firebase]   # o que o app usa: Firebase, Mixpanel ou os dois; sem a linha, nenhum é baixado

targets:
  App:
    dependencies:
      - package: CoreKit
        product: CoreKitNavigation
      - package: CoreKit
        product: CoreKitFirebase
```

Quem usa o `CoreKitFirebase` ou o `CoreKitMixpanel` sem ligar o trait não compila, e o erro diz o que ligar. Num
`Package.swift`, é o argumento `traits: ["Firebase"]` do `.package(url:from:traits:)`.

```swift
Analytics.setCollectionEnabled(settings.analyticsEnabled)   // a escolha salva do usuário, antes do start
Analytics.start(engines: [.firebase()], policy: .storeBuildsOnly)
```

Ação que grava, num modelo `@MainActor @Observable`:

```swift
private let saving = SingleFlight()
var isSaving: Bool { saving.isRunning }

func save() {
    saving.launch { await self.repository.save(self.form) }
}
```

O que fica em cada app: nomes de evento, ids de produto, chaves dos motores, o enum de destinos, quando pedir
avaliação e a tela de recuperação do banco. No `project.yml` do app continuam `-ObjC` e o script de dSYM do
Crashlytics.

## Verificar

```sh
COREKIT_ALL_TRAITS=1 xcodebuild -scheme CoreKit-Package -destination 'platform=iOS Simulator,name=iPhone 17' test
```

A variável liga os dois traits, porque o `xcodebuild` não tem opção para isso. Sem ela, os testes do Firebase e do Mixpanel
nem são compilados, e dois testes falham para avisar. No Xcode aberto neste pacote, o código das duas partes aparece
desligado.

Licença MIT.
