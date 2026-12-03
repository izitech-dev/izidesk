import 'package:dash_chat_2/dash_chat_2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/izidesk_operador_visual.dart'
    show izideskOperador, IzCores, IzSobre, izIcone, izTexto, izideskNomeDaEstacao;
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import '../../mobile/pages/home_page.dart';

enum ChatPageType {
  mobileMain,
  desktopCM,
}

class ChatPage extends StatelessWidget implements PageShape {
  late final ChatModel chatModel;
  final ChatPageType? type;

  ChatPage({ChatModel? chatModel, this.type}) {
    this.chatModel = chatModel ?? gFFI.chatModel;
  }

  @override
  final title = translate("Chat");

  @override
  final icon = unreadTopRightBuilder(gFFI.chatModel.mobileUnreadSum);

  @override
  final appBarActions = [
    PopupMenuButton<MessageKey>(
        tooltip: "",
        icon: unreadTopRightBuilder(gFFI.chatModel.mobileUnreadSum,
            icon: Icon(Icons.group)),
        itemBuilder: (context) {
          // only mobile need [appBarActions], just bind gFFI.chatModel
          final chatModel = gFFI.chatModel;
          return chatModel.messages.entries.map((entry) {
            final key = entry.key;
            final user = entry.value.chatUser;
            final client = gFFI.serverModel.clients
                .firstWhereOrNull((e) => e.id == key.connId);
            final connected =
                gFFI.serverModel.clients.any((e) => e.id == key.connId);
            return PopupMenuItem<MessageKey>(
              child: Row(
                children: [
                  Icon(
                          key.isOut
                              ? Icons.call_made_rounded
                              : Icons.call_received_rounded,
                          color: MyTheme.accent)
                      .marginOnly(right: 6),
                  Text("${user.firstName}   ${user.id}"),
                  if (connected)
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color.fromARGB(255, 46, 205, 139)),
                    ).marginSymmetric(horizontal: 2),
                  if (client != null)
                    unreadMessageCountBuilder(client.unreadChatMessageCount)
                        .marginOnly(left: 4)
                ],
              ),
              value: key,
            );
          }).toList();
        },
        onSelected: (key) {
          gFFI.chatModel.changeCurrentKey(key);
        })
  ];

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: chatModel,
      child: Container(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Consumer<ChatModel>(
          builder: (context, chatModel, child) {
            final readOnly = type == ChatPageType.mobileMain &&
                    (chatModel.currentKey.connId == ChatModel.clientModeID ||
                        gFFI.serverModel.clients.every((e) =>
                            e.id != chatModel.currentKey.connId ||
                            chatModel.currentUser == null)) ||
                type == ChatPageType.desktopCM &&
                    gFFI.serverModel.clients
                            .firstWhereOrNull(
                                (e) => e.id == chatModel.currentKey.connId)
                            ?.disconnected ==
                        true;
            // IZIDESK Operador: a conversa da amostra repaginacao-v1, item 7.
            if (izideskOperador && type == null) {
              return _izConversa(context, chatModel, readOnly);
            }
            return Stack(
              children: [
                LayoutBuilder(builder: (context, constraints) {
                  final chat = DashChat(
                    onSend: chatModel.send,
                    currentUser: chatModel.me,
                    messages: chatModel
                            .messages[chatModel.currentKey]?.chatMessages ??
                        [],
                    readOnly: readOnly,
                    inputOptions: InputOptions(
                      focusNode: chatModel.inputNode,
                      textController: chatModel.textController,
                      inputTextStyle: TextStyle(
                          fontSize: 14,
                          color: Theme.of(context).textTheme.titleLarge?.color),
                      inputDecoration: InputDecoration(
                        isDense: true,
                        hintText: translate('Write a message'),
                        filled: true,
                        fillColor: Theme.of(context).colorScheme.background,
                        contentPadding: EdgeInsets.all(10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10.0),
                          borderSide: const BorderSide(
                            width: 1,
                            style: BorderStyle.solid,
                          ),
                        ),
                      ),
                      sendButtonBuilder: defaultSendButton(
                        padding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 0),
                        color: MyTheme.accent,
                        icon: Icons.send_rounded,
                      ),
                    ),
                    messageOptions: MessageOptions(
                      showOtherUsersAvatar: false,
                      showOtherUsersName: false,
                      textColor: Colors.white,
                      maxWidth: constraints.maxWidth * 0.7,
                      messageTextBuilder: (message, _, __) {
                        final isOwnMessage = message.user.id.isBlank!;
                        return Column(
                          crossAxisAlignment: isOwnMessage
                              ? CrossAxisAlignment.end
                              : CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(message.text,
                                style: TextStyle(color: Colors.white)),
                            Text(
                              "${message.createdAt.hour}:${message.createdAt.minute.toString().padLeft(2, '0')}",
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 8,
                              ),
                            ).marginOnly(top: 3),
                          ],
                        );
                      },
                      messageDecorationBuilder:
                          (message, previousMessage, nextMessage) {
                        final isOwnMessage = message.user.id.isBlank!;
                        return defaultMessageDecoration(
                          color:
                              isOwnMessage ? MyTheme.accent : Colors.blueGrey,
                          borderTopLeft: 8,
                          borderTopRight: 8,
                          borderBottomRight: isOwnMessage ? 2 : 8,
                          borderBottomLeft: isOwnMessage ? 8 : 2,
                        );
                      },
                    ),
                  ).workaroundFreezeLinuxMint();
                  return SelectionArea(child: chat);
                }),
              ],
            ).paddingOnly(bottom: 8);
          },
        ),
      ),
    );
  }

  /// IZIDESK Operador: as mensagens da pessoa à esquerda (caixa clara) e as suas à direita (em
  /// ciano), com "quem · hora" em cima; o campo e o botão de enviar do Operador.
  Widget _izConversa(BuildContext context, ChatModel chatModel, bool readOnly) {
    final c = IzCores.of(context);
    String hora(DateTime t) => '${t.hour}:${t.minute.toString().padLeft(2, '0')}';
    OutlineInputBorder borda(Color cor, double largura) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: cor, width: largura),
        );
    return Container(
      color: c.surf2,
      child: LayoutBuilder(builder: (context, constraints) {
        final chat = DashChat(
          onSend: chatModel.send,
          currentUser: chatModel.me,
          messages: chatModel.messages[chatModel.currentKey]?.chatMessages ?? [],
          readOnly: readOnly,
          inputOptions: InputOptions(
            focusNode: chatModel.inputNode,
            textController: chatModel.textController,
            inputTextStyle: izTexto(13, c.texto),
            inputToolbarStyle: BoxDecoration(
              color: c.surf,
              border: Border(top: BorderSide(color: c.linha, width: 1)),
            ),
            inputToolbarMargin: EdgeInsets.zero,
            inputToolbarPadding: const EdgeInsets.all(10),
            inputDecoration: InputDecoration(
              isDense: true,
              hintText: 'Escreva uma mensagem',
              hintStyle: izTexto(13, c.apagado),
              filled: true,
              fillColor: c.surf,
              // Sem o cinza do tema com o mouse em cima (amostra acabamento-v1, item 4).
              hoverColor: Colors.transparent,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              border: borda(c.linha2, 1),
              enabledBorder: borda(c.linha2, 1),
              focusedBorder: borda(c.ciano, 1.5),
            ),
            sendButtonBuilder: (send) => Padding(
              padding: const EdgeInsets.only(left: 8),
              child: IzSobre(
                aoTocar: send,
                builder: (sobre) => Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: sobre ? c.ciano.withOpacity(0.88) : c.ciano,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: izIcone('enviarMsg', 16, c.cianoTinta),
                ),
              ),
            ),
          ),
          messageOptions: MessageOptions(
            showOtherUsersAvatar: false,
            showOtherUsersName: false,
            showTime: false,
            maxWidth: constraints.maxWidth * 0.8,
            messagePadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            // A margem à direita é o lugar da barra de rolagem (amostra acabamento-v1, item 1).
            marginDifferentAuthor: const EdgeInsets.only(top: 15, right: 8),
            marginSameAuthor: const EdgeInsets.only(top: 2, right: 8),
            top: (message, previous, next) {
              final minha = message.user.id == chatModel.me.id;
              final quem = minha
                  ? 'Você'
                  : (message.user.firstName?.isNotEmpty == true
                      ? message.user.firstName!
                      : izideskNomeDaEstacao(chatModel.currentKey.peerId));
              return Padding(
                padding: const EdgeInsets.fromLTRB(2, 6, 2, 3),
                child: Text('$quem · ${hora(message.createdAt)}',
                    style: izTexto(11, c.apagado, w: FontWeight.w600)),
              );
            },
            messageTextBuilder: (message, _, __) {
              final minha = message.user.id == chatModel.me.id;
              return Text(message.text,
                  style: izTexto(13, minha ? c.cianoTinta : c.texto, lh: 18));
            },
            messageDecorationBuilder: (message, previous, next) {
              // As suas mensagens: o `me` do motor tem id próprio (um UUID), nunca vazio
              // (Teste 6, amostra acabamento-v1, item 4).
              final minha = message.user.id == chatModel.me.id;
              return BoxDecoration(
                color: minha ? c.ciano : c.surf,
                border: minha ? null : Border.all(color: c.linha, width: 1),
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(12),
                  topRight: const Radius.circular(12),
                  bottomLeft: Radius.circular(minha ? 12 : 4),
                  bottomRight: Radius.circular(minha ? 4 : 12),
                ),
              );
            },
          ),
        ).workaroundFreezeLinuxMint();
        return SelectionArea(child: chat);
      }),
    );
  }
}
