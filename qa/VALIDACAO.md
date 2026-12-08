# Validação local

Ambiente: macOS 15.6, Apple Silicon, Swift 6.1.2 / Command Line Tools. Aplicativo compilado para macOS 14 ou superior.

## Persistência, imagens e integração

`python3 scripts/run-tests.py`: **25 métodos aprovados, 0 falhas, 0 skips**.

O Mac tem somente Command Line Tools, sem runtime XCTest. O runner executa os métodos das fontes XCTest com asserções locais explícitas em `scripts/TestAssertions.swift`; o código do produto não inclui esse runner. Todos os testes usam diretórios temporários próprios. O resultado completo está em `qa/test-results.txt`.

Cobertura: criação de projetos e colunas, ordem dos cards, arquivar/restaurar, restrições de exclusão, propriedade de registros, rollback de lotes, FKs compostas, reabertura do SQLite, rejeição de versão futura, comentários somente com imagem, checklist e proteção de metadados. Imagens PNG/JPEG/HEIC, TIFF colado convertido, limites, miniaturas, cópia independente da origem, caminhos e links simbólicos. Integração verifica limpeza de arquivos após erro do banco ou de importação e exclusão após commit.

## Interface nativa

Validada via automação da interface do próprio macOS, com o bundle QA e dados separados em `MeuTrabalho-QA`:

- Projeto criado com três colunas e tarefa criada por ⌘N.
- Título, descrição e etiquetas com acentos salvos; checklist adicionado e concluído.
- PNG sintético importado, miniatura exibida e comentário salvo.
- Fechar com comentário pendente exibiu confirmação; cancelar preservou o rascunho.
- Mudança de coluna pelo seletor, busca sem acentos por etiqueta, arquivar e restaurar.
- Reabertura manteve tarefa, checklist, comentário e imagem.
- Layout nativo conferido no modo escuro do Mac.

A versão QA não usa a pasta de dados principal. Nenhum dado da Deeliv ou do CRM foi usado ou alterado.

## Limite da validação por automação

A mudança de coluna pelo menu contextual **Mover para** também foi validada visualmente. O arraste usa as APIs nativas `onDrag`/`onDrop` com `NSItemProvider` de texto, valida projeto/estado/ordem e está implementado para mover entre colunas e inserir antes de outro card. Porém, as tentativas de arraste pela automação nativa não provocaram movimentação, mesmo após ajustes de área de destino e origem sem Button. O gesto precisa de conferência manual; não foi declarado aprovado. O menu e o seletor oferecem a movimentação validada.

## Correção 1.0.1 — Adicionar tarefa

O acionamento por acessibilidade funcionava, mas o clique no rodapé não alcançava o botão. A ação passou para dentro da lista rolável de cada coluna, logo após os cards, com área explícita de clique. As colunas agora têm altura definida pela janela, a decoração ignora cliques e o observador de fechamento da janela usa somente o delegate, sem inserir uma view invisível no conteúdo.

Validação nativa com clique em coordenadas do mouse: botão de Concluído com cards abriu Nova tarefa na coluna Concluído; botão de Em andamento vazia abriu Nova tarefa em Em andamento. Dados de teste exclusivamente no bundle QA.
