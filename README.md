# Meu Trabalho

Aplicativo pessoal nativo para macOS 14 ou superior. Funciona sem conta, internet, servidor ou dependências externas.

## Usar

Abra **Meu Trabalho.app**. Crie um projeto e adicione tarefas às colunas. Arraste cards para mudar a ordem ou o andamento; os menus das colunas permitem renomear, reorganizar, adicionar e remover colunas vazias. Uma coluna pode representar tarefas concluídas.

Clique em um card para editar título, descrição, etiquetas, prazo e checklist. Os campos são salvos automaticamente. Escreva comentários e clique em **Adicionar comentário** para gravá-los. Você pode anexar imagens aos cards e comentários; as imagens são copiadas para a pasta local. Use a opção de colar imagem para capturas de tela copiadas.

A busca encontra tarefas pelo título, descrição e etiquetas em todos os projetos. A seção Arquivadas permite localizar e restaurar tarefas. Excluir definitivamente um card ou projeto também remove suas imagens; a ação exige confirmação.

Atalhos: **⌘N** nova tarefa, **⌘⇧N** novo projeto, **⌘F** busca. O app avisa antes de sair com um comentário não enviado ou uma alteração que não conseguiu salvar.

## Dados locais

Tudo fica em `~/Library/Application Support/MeuTrabalho/`: banco `trabalho.sqlite3` e imagens em `attachments/`. O menu do app tem a opção **Mostrar pasta de dados**.

Não há sincronização nem backup automático. Apagar essa pasta apaga os dados. Remover somente o aplicativo mantém os dados. Para fazer uma cópia manual completa, feche o app e copie a pasta inteira para outro local.

## Compilar

Requer Swift 6 e Command Line Tools da Apple. Na pasta do código:

```sh
python3 scripts/run-tests.py
scripts/bundle.sh release
```

O comando de testes executa os métodos da suíte com asserções locais, sem precisar do runtime XCTest que não acompanha o Command Line Tools. Com Xcode completo, também é possível usar `swift test`.

O app estará em `dist/Meu Trabalho.app`. O script cria o ícone e uma assinatura local ad hoc, sem certificado de distribuição. O bundle é para uso neste Mac; não é uma distribuição notarizada.

Para validação isolada, use `scripts/bundle.sh qa`. Esse bundle usa `~/Library/Application Support/MeuTrabalho-QA/`, sem acessar a pasta de dados principal.

## Implementação

SwiftUI/AppKit, SQLite do sistema e ImageIO. Banco com chaves estrangeiras, transações e versão de esquema. Importação valida o conteúdo PNG, JPEG ou HEIC (até 25 MiB); imagens TIFF da área de transferência são convertidas em PNG. Os arquivos recebem nomes UUID e miniaturas com cache limitado.
