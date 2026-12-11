#!/usr/bin/env sh
#
# Copyright (c) 2026, Manfred Güntner
#   SPDX-License-Identifier: BSD-2-Clause 
#
# MCP2.0 implemetation with AI help !
#
# AI chat frontend with MCP 2.0 integration.
#    MCP is meant for @home and supports only one URL
#     
#
# Requires shui-tools, jq, curl, md2ansi
# https://github.com/manfredguentner/shui-tools
# https://github.com/manfredguentner/md2ansi.pl
#
# Requieres tinymcp IF -s3 is used. -s3 is VERY EXPERIMENTAL !!
# https://github.com/manfredguentner/tinymcp
# 
# Requires $EDITOR to be set (shedit likes it too)
#
##########################################################################

##########################################################################
set -eu

## Configuration

# llm server
lurl="http://192.168.178.67:9931"
#lapikey="e1d3e55943f0c37c45ed8b30be40ad44d3c6af00680fcaaedfc0033183447d8b"
lapikey=""
# MCP 2.0 tool server
turl="http://192.168.178.18:8000/mcp"


## End of Configuration


t_on=0;


## Script uses a main function. getopts is at the bottom of code.


## Main
main()
{

  while :; do
    # width and height of terminal or default
    twidth=$(stty size | cut -d' ' -f2)
    theight=$(stty size | cut -d' ' -f1)
    twidth="${twidth:-79}"
    theight="${theight:-0}"

    # program just startet and we display old chat if available
    if [ "${init}" -eq 0 ]; then
      chatlen=$(json_len "${chatson}")
      if [ "${chatlen}" -gt 0 ]; then
          chatdbuf_len=$(wc -l <"${chatdbuf}")
      
          if [ "${chatdbuf_len}" -gt 0 ]; then
            tail -n "${chatdbuf_len}" "${chatdbuf}"
          else
            i=0

            while [ "$i" -lt "$chatlen" ]; do
              nome=$(json_idx_field "${chatson}" "$i" "name")
              if [ "${nome}" = "${you}" ]; then
                shbar -p "${you}" -bum | tee -a "${chatdbuf}"
                printf "\n" | tee -a "${chatdbuf}"
              else
                shbar -p "${char}" -bum | tee -a "${chatdbuf}"
                printf "\n" | tee -a "${chatdbuf}"
              fi
              json_idx_field "${chatson}" "$i" "content" |
              md2ansi -x | tee -a "${chatdbuf}"
              printf "\n" | tee -a "${chatdbuf}"
              i=$((i+1))
            done
          fi
      else
        printf "\n"
      fi
      init=1
    else
      printf "\n"
    fi
    
    # cockpit mode :)
    sb=""
    if [ "${reasoning}" = "true" ]; then
      sb=":r"
    fi
    if [ "${submit}" = "" ]; then
      sb="${sb}:d"
    else
      sb="${sb}:e"
    fi
    shbar -bu \
          -p "Text input [ctx:${ptoken:-0}/${n_ctx} chat:${chatprefix} ${sb}] "
    # cockpit end  

    # user input    
    set +e
    gump=$(shedit "${submit}" -w -r4)

    #printf "\033[1A"
    #printf "\033[2K\n"

    # abort key. $?=1 
    if [ "$?" -eq 1 ]; then 
      set -e
      init=0
      continue
    fi
    printf "\033[2K\n"
    set -e

    # command interface for slash commands
    case "${gump}" in
      "#escq#"|/quit|"#esce#"|/exit)
        # quit chat
        break
      ;;
      /submit)
        # toggles Enter-CTRL-D as submit keys
        case "${submit}" in
          '') submit="-x";;
          -x) submit="";;
        esac
        json_config_set "${path}/config.json" "submit" "${submit}"
        printf "\033[3A"
        continue
      ;;  
      /reasoning)
      # toggle reasoning on-off        
        case "${reasoning}" in
          true)  reasoning="false";;
          false) reasoning="true";;
        esac
        json_config_set "${path}/config.json" "reasoning" "${reasoning}"
        printf "\033[3A"
        continue
      ;;
      /reset)
        # reset chat but not profiles if available
        printf "%s\n" "[]" >"${chatson}"
        # reset chat memory  
        printf "%s" "" >"${chatext}"
        ptoken=0
        json_config_set "${path}/config.json" "token" "${ptoken}"
        rm "${chatdbuf}"
        touch "${chatdbuf}"
        chatdbuf_len=0
        init=0
        printf "\033[3A"
        clear
        continue
      ;;
      /pager|"#escp#"|pg)
        # pager to scroll back on long answers or the whole chat
        chatdbuf_len=$(wc -l <"${chatdbuf}")
        if [ "${chatdbuf_len}" -gt "${theight}" ]; then
          #cat "${chatdbuf}" | shselect -L -r0
           shselect -L -r0 <"${chatdbuf}"
          init=0
        else
          printf "\033[3A"
        fi
        continue
      ;;
      /source)
        # as pager but shows the original message unfiltered
        tmp=$(json_len "${chatson}")
        if [ "${tmp}" -gt 0 ]; then
          jq -j '
                .[] | 
                " \(if .name == null then "null" else .name end):\n\n" +
                "\(if .content == null then "null" else .content end)\n\n"' \
             "${chatson}" | shselect -L -r0
          init=0
        else
          printf "\033[3A"
        fi
        continue
      ;;
      /newchat)
        # create a new chat
        chatprefix=$(date -u +"%Y-%m-%d_%H-%M-%S")
        json_config_set "${path}/config.json" "chat" "${chatprefix}"
        
        chatson="$path/chats/${chatprefix}-chatson.json"
        printf "%s\n" "[]" >"${chatson}"
        chatext="${path}/chats/${chatprefix}-chatmemory.txt"
        touch "${chatext}"
        chatdbuf="${path}/chats/${chatprefix}-chatdbuf.txt"
        touch "${chatdbuf}"
        printf "\033[3A"
        init=0
        continue
      ;;
      /selectchat)
        # select an existing chat
        set +e
        tmp=$(find "${path}"/chats/ -maxdepth 1 -name "*-chatson.json" |
              sed 's|.*/||; s/-chatson.json//' |
              shselect -s
        )   
        # ESC is abort key and returns $?=1
        if [ "$?" -eq 1 ]; then
          set -e
          init=0
          printf "\033[2A"
          continue
        fi
        set -e

        # to the current selection, then do nothing
        if [ "${tmp}" = "${chatprefix}" ]; then
          printf "\033[1A"
          continue       
        else
          chatprefix="${tmp}"
          json_config_set "${path}/config.json" "chat" "${chatprefix}"

          chatson="$path/chats/${chatprefix}-chatson.json"
          chatext="${path}/chats/${chatprefix}-chatmemory.txt"
          chatdbuf="${path}/chats/${chatprefix}-chatdbuf.txt"
          init=0
          printf "\033[1A"
          continue
        fi
      ;;
      /deletechat)
# TODO: is all cleaned up
# nichts löschen was nicht existiert mit -f prüfen
# chatdbuf.txt prüfen
        # deletes a chat
        set +e
        tmp=$(find "${path}"/chats/ -maxdepth 1 -name "*-chatson.json" |
              sed 's|.*/||; s/-chatson.json//' |
              grep -v "${chatprefix}" |
              shselect -s
        )

        # ESC is abort and $?=1
        if [ "$?" -eq 1 ]; then
          set -e
          init=0
          printf "\033[1A"
          continue
        fi
        set -e
       
        printf "Do you really want to delete %s ? (y/n) [y]: " "${tmp}"
        read -r answer
        case "$answer" in
          y|Y|"")  
              rm -f "${path}"/chats/"${tmp}"-chatson.json
              rm -f "${path}"/chats/"${tmp}"-chatmemory.txt
              rm -f "${path}"/chats/"${tmp}"-chatdbuf.txt
            ;;
        esac
        
        printf "\033[4A"
        continue
      ;;
      /renamechat)
# TODO are all files renamed ?
        # rename the current chat
        set +e
        tmp=$(printf "%s" "${chatprefix}" | shedit -o)
        set -e
        # replace space with underscore
        tmp=$(printf "%s" "${tmp}" | sed 's/ /_/g')
        # empty string ?
        if [ "${tmp}" = "" ]; then
          printf "\033[2A"
          continue
        fi
        # input ist the same as output ?
        if [ "${tmp}" = "${chatprefix}" ]; then
          printf "\033[2A"
          continue
        fi
        tmp2=$(find "${path}"/chats/ -maxdepth 1 -name "*-chatson.json" |
               sed 's|.*/||; s/-chatson.json//' |
               grep -i "${tmp}" || true
        )
        # Name exists already ?
        if [ "${tmp2}" != "" ]; then
          printf "\033[2A"
          continue
        fi
    
        mv "$path/chats/${chatprefix}-chatson.json" \
           "$path/chats/${tmp}-chatson.json"
        mv "${path}/chats/${chatprefix}-chatmemory.txt" \
           "${path}/chats/${tmp}-chatmemory.txt"
        mv "${path}/chats/${chatprefix}-chatdbuf.txt" \
           "${path}/chats/${tmp}-chatdbuf.txt"
        
        json_config_set "${path}/config.json" "chat" "${tmp}"

        chatprefix="${tmp}"
        chatson="$path/chats/${chatprefix}-chatson.json"
        chatext="${path}/chats/${chatprefix}-chatmemory.txt"
        chatdbuf="${path}/chats/${chatprefix}-chatdbuf.txt"
        init=0
        
        printf "\033[1A"
        continue
      ;;
      /clr|/clear)
        # redraw screen
        init=0
        continue
      ;;
      /edit)
        # edit chat JSON. There is a backup ;)
        cp "${chatson}" "${chatson}.preedit"
        "${EDITOR:-vi}" "${chatson}"
        init=0
        # reset double buffer after edit
        printf "" >"${chatdbuf}"
        continue
      ;;
      /help|"#esch#")
        do_usage | less -R
        printf "\033[3A"
        continue
      ;;  
      /*)
        # garbage collection for slash commands
        do_usage | less -R
        printf "\033[3A"
        continue
      ;;
      '')
        # Hitting submit accidentaly 
        printf "\033[3A"
        continue
      ;;
    esac

    # Print user input to screen
    printf "\033[2A\033[2K"
    
    shbar -p "${you}" -bum | tee -a "${chatdbuf}"
    printf "\n%s\n\n" "${gump}" | md2ansi -x -w "${twidth}" | 
      tee -a "${chatdbuf}"
    
    # append it to chat json
    json_chat_append "${chatson}" "user" "${you}" "${gump}"

    # create context.
    # system prompt
    systemprompt=$(print_system_prompt |
                   sed "s/{{char}}/${char}/g; 
                        s/{{you}}/${you}/g;
                        s/{{cols}}/${twidth}/g"
    )
    # the chat
    tmp=$(jq -j '
            .[] | 
            "*\(if .name == null then "null" else .name end):*\n" +
            "```text\n" +
            "\(if .content == null then "null" else .content end)\n" +
            "```\n"
            ' "${chatson}"
    )
    # the memories
    usermemory=$(sed "s/{{char}}/${char}/g; s/{{you}}/${you}/g" \
                 "${path}/usermemory.txt"
    )
    llmmemory=$(sed "s/{{char}}/${char}/g; s/{{you}}/${you}/g" \
                "${path}/llmmemory.txt"
    )
    chatmemory=$(cat "${chatext}")

    # merge ist all together as markdown

    case "${summary}" in
      0) prompt=$(build_prompt "${systemprompt}" "${tmp}")
         ;;
      1)
         prompt=$(build_prompt "${systemprompt}" \
                  "${chatmemory}" \
                  "${tmp}"
         )
         ;;
      2)
         prompt=$(build_prompt "${systemprompt}" \
                          "${usermemory}" \
                          "${llmmemory}" \
                          "${chatmemory}" \
                          "${tmp}"
         )
         ;;
      3)
         prompt=$(build_prompt "${systemprompt}" \
                          "${usermemory}" \
                          "${llmmemory}" \
                          "${chatmemory}" \
                          "${tmp}"
         )
         ;; 
    esac
echo "$summary" >>debug.log
echo "$prompt" >>debug.log    
    payload=$(printf '%s' "${prompt}" | json_make_user_msg)

    # and send it to llm (with MCP tool-loop)

    tool_iter=0
    mcp_id=3
    api_err=0
    tool_limit_hit=0
    while :; do
      printf "\r\033[K\033[5mThinking...\033[25m"
      response=$(call_llm "${payload}" 1.0 "${reasoning}") || {
                 printf '\r\033[KAPI-call error\n' >&2
                 api_err=1
                 break
      }

      tc_len=$(printf '%s' "${response}" |
        jq -r '
          if (type == "object") and
             (.choices | type == "array") and
             (.choices[0] | type == "object") and
             (.choices[0].message | type == "object") and
             (.choices[0].message.tool_calls | type == "array")
          then (.choices[0].message.tool_calls | length)
          else 0
          end
        ' 2>/dev/null || echo 0
      )
      tc_len="${tc_len:-0}"

      if [ "${t_on}" -ne 1 ] || [ "${tc_len}" -eq 0 ]; then
        break
      fi

      if [ "${tool_iter}" -ge 10 ]; then
        printf "\r\033[K\n"
        shbar -p "${char}" -bum | tee -a "${chatdbuf}"
        tmp="Tool limit reached (max. 10 calls)"
        printf "\n%s\n\n" "${tmp}" |
                        md2ansi -x |
                        tee -a "${chatdbuf}"

        # append answer to the context
        json_chat_append "${chatson}" "assistant" "${char}" "${tmp}"
        tool_limit_hit=1
        break
      fi

      tool_iter=$((tool_iter + 1))
      msg=$(printf '%s' "${response}" |
        jq -c '
          .choices[0].message | {
            role: (.role // "assistant"),
            content: (.content // null),
            tool_calls: .tool_calls
          }
        '
      )

      payload=$(printf '%s\n%s\n' "${payload}" "${msg}" |
        jq -sc '.[0] + [.[1]]'
      )

      tc_i=0
      while [ "${tc_i}" -lt "${tc_len}" ]; do
        tc=$(printf '%s' "${response}" |
          jq -c --argjson i "${tc_i}" '.choices[0].message.tool_calls[$i]'
        )
        tc_id=$(printf '%s' "${tc}" |
          jq -r '
              if (type == "object") and (.id != null) and (.id != false) then 
                .id 
              else 
                "" 
              end'
        )
        tc_name=$(printf '%s' "${tc}" |
          jq -r '
              if (type == "object") 
                and (.function | type == "object") 
                and (.function.name != null) 
                and (.function.name != false) 
              then 
                .function.name 
              else 
                "" 
              end'
        )
        tc_args=$(printf '%s' "${tc}" |
          jq -c '
            if (type == "object") and (.function | type == "object") then
              .function.arguments as $a |
              if ($a | type == "string") then
                if $a == "" then {} else (try ($a | fromjson) catch {}) end
              elif ($a | type == "number") then
                $a
              elif ($a | type == "object") then
                $a
              else
                {}
              end
            else
              {}
            end
          '
        )

        printf "\r\033[K\033[90m[Tool: %s]\033[0m" "${tc_name}"
        tc_res=$(call_mcp_tool "${tc_name}" "${tc_args}" "${mcp_id}")
        mcp_id=$((mcp_id + 1))

        tc_msg=$(printf '%s' "${tc_res}" |
          jq -Rsc --arg id "${tc_id}" --arg name "${tc_name}" '{
            role: "tool",
            tool_call_id: $id,
            name: $name,
            content: .
          }'
        )
        payload=$(printf '%s\n%s\n' "${payload}" "${tc_msg}" |
          jq -sc '.[0] + [.[1]]'
        )

        tc_i=$((tc_i + 1))
      done
    done
    #if [ "${api_err}" -eq 1 ]; then
    if [ "${api_err}" -eq 1 ] || [ "${tool_limit_hit}" -eq 1 ]; then
      continue
    fi
    
    # Extract reasoning
    # Disabled because unused but not discarded
    # reas=$(printf '%s' "${response}" |
    #   json_get_path choices 0 message reasoning_content
    # )

    #if [ "${reasoning}" = "true" ]; then
      printf "\r\033[K\n"
    #fi

    # Extract content from json
    answer=$(printf '%s' "${response}" |
      json_get_path choices 0 message content
    )
    # Extract the token total
    tmp=$(printf '%s' "${response}" |
      json_get_path usage prompt_tokens
    )
    ptoken="${tmp:-0}"
    json_config_set "${path}/config.json" "token" "${ptoken}"

# validate if answer was not empty

    text="${answer}"

    # db was here

    if [ "${text}" != "" ]; then
      answer=$(printf "%s\n" "${text}" | sed '/./,$!d')

      shbar -p "${char}" -bum | tee -a "${chatdbuf}"
      printf "\n%s\n\n" "${answer}" | 
                        md2ansi -x | 
                        tee -a "${chatdbuf}"
    
      # append answer to the context
      json_chat_append "${chatson}" "assistant" "${char}" "${answer}"

      # Should we do a summary ?
      # 30% of context but not more then 10k
      if [ "${n_ctx}" -gt 99 ]; then
        tmp=$(((n_ctx/100)*30))
        if [ "${tmp}" -gt 10000 ]; then
          conlength=10000
        else
          conlength="${tmp}"
        fi

        if [ "${ptoken}" -ge "${conlength}" ]; then 
          tmp=$(json_len "${chatson}")
          if [ "${summary}" -gt 0 ] && [ "${tmp}" -gt 8 ]; then
            printf "\n\033[90m%s\033[0m" "[Summary@${ptoken} ctx]"
            start_time=$(date +%s)
            do_summary
            end_time=$(date +%s)
            duration=$((end_time - start_time))
            printf "\033[90m%s\033[0m" "[${duration}s]"
            printf "\n"
          fi
        fi
      fi
    fi
  done
}

do_summary()
{
  # no tools allowed in sumamry
  old_llm_tools_json="${llm_tools_json}"
  llm_tools_json=""

  # maybe first run ?
  if [ -f "${chatson}.back" ]; then
    first_run=0
  else
    first_run=1
  fi

  if [ "${summary}" -ge 1 ]; then
    # get the prompt from here-doc
    summary_prompt=$(print_summary_prompt |
                     sed "s/{{char}}/${char}/g; s/{{you}}/${you}/g")

    # get the slices to be summed up
    # check if there are 8 messages  

    cslice=$(jq -j '
        select(length > 8) |
        .[:-8][] |
        select(type != "object" or .role != "database") |
        "*\(.name):*\n" +
        "```text\n" +
        "\(.content)\n" +
        "```\n\n"
        ' "${chatson}"
    )

    summary_prompt="${summary_prompt}\n${cslice}"
    # Create a json for llm
    summary_prompt=$(printf '%s' "${summary_prompt}" | json_make_user_msg)
    # call llm
    response=$(call_llm "${summary_prompt}" 0.3 "${reasoning}") || {
      printf 'API-call error\n' >&2
      llm_tools_json="${old_llm_tools_json}"
      return 0
    }

    # Extract content from json
    answer=$(printf '%s' "${response}" |
      json_get_path choices 0 message content
    )

    cp "${chatext}" "${chatext}.backup"
    printf "%s\n" "${answer}" >"${chatext}"

    # remove all blocks the last 8 messages

    tmp=$(json_len "${chatson}")
    if [ "${tmp}" -gt 8 ]; then
      jq 'if length > 8 then .[-8:] else . end' "${chatson}" > "${chatson}.tmp"
      cp "${chatson}" "${chatson}.back"
      mv "${chatson}.tmp" "${chatson}"
      # reset double buffer
      printf "" >"${chatdbuf}"
      init=0
    fi
  fi
  ## end of chat summary

  if [ "${summary}" -ge 2 ]; then
    # user Zusammenfassung
    user_summary_prompt=$(print_user_summary_prompt |
                          sed "s/{{char}}/${char}/g; s/{{you}}/${you}/g")
    tmp=$(cat "${chatext}")
    user_summary_prompt="${user_summary_prompt}\n${tmp}\n${cslice}" 
  
    # Create a json for llm
    user_summary_prompt=$(printf '%s' "${user_summary_prompt}" \
                          | json_make_user_msg)
    # call llm
    response=$(call_llm "${user_summary_prompt}" 0.3 "${reasoning}") || {
        printf 'API-call error\n' >&2
    }

    # Extract content from json
    answer=$(printf '%s' "${response}" |
      json_get_path choices 0 message content
    )
  
    printf "%s\n" "${answer}" >"${path}/usermemory.txt"

    # AI self-memory

    llm_summary_prompt=$(print_llm_summary_prompt |
                       sed "s/{{char}}/${char}/g; s/{{you}}/${you}/g")

    tmp=$(cat "${path}/llmmemory.txt")

    llm_summary_prompt="${llm_summary_prompt}\n${tmp}\n${cslice}"
  
    llm_summary_prompt=$(printf '%s' "${llm_summary_prompt}" \
                         | json_make_user_msg)
    # call llm
    response=$(call_llm "${llm_summary_prompt}" 0.3 "${reasoning}") || {
        printf 'API-call error\n' >&2
    }
    answer=$(printf '%s' "${response}" |
      json_get_path choices 0 message content
    )
  
    printf "%s\n" "${answer}" > "${path}/llmmemory.txt"
  fi

  ### BEGIN EXPERIMENTAL ###
  ### Script assumes you know what you are doing :)
  ### Means a tool server is running and the *right* tools are available
  ###
  # save memories with tool.
  if [ "${summary}" -eq 3 ] && [ "${t_on}" -eq 1 ]; then
    # is there a backup to compare to ?
    if [ "${first_run}" -eq 0 ]; then
      meta_msgs=$(print_meta_prompt |
        jq -Rs --rawfile old "${chatson}.back" --rawfile new "${chatson}" '
          split("{{OLD}}") | join($old) |
          split("{{NEW}}") | join($new) |
          [{ role: "user", content: . }]
        '
      )

      # switch tools back on for memory extraction
      llm_tools_json="${old_llm_tools_json}"

      meta_iter=0
      meta_mcp_id=100
      while :; do
        response=$(call_llm "${meta_msgs}" 0.3 "${reasoning}") || {
          printf 'API-call error\n' >&2
          break
        }

        tc_len=$(printf '%s' "${response}" |
          jq -r '
            if (type == "object") and
               (.choices | type == "array") and
               (.choices[0] | type == "object") and
               (.choices[0].message | type == "object") and
               (.choices[0].message.tool_calls | type == "array")
            then (.choices[0].message.tool_calls | length)
            else 0
            end
          ' 2>/dev/null || echo 0
        )
        tc_len="${tc_len:-0}"

        if [ "${tc_len}" -eq 0 ] || [ "${meta_iter}" -ge 10 ]; then
          break
        fi

        meta_iter=$((meta_iter + 1))

        msg=$(printf '%s' "${response}" |
          jq -c '
            .choices[0].message | {
              role: (.role // "assistant"),
              content: (.content // null),
              tool_calls: .tool_calls
            }
          '
        )
        meta_msgs=$(printf '%s\n%s\n' "${meta_msgs}" "${msg}" |
          jq -sc '.[0] + [.[1]]'
        )

        tc_i=0
        while [ "${tc_i}" -lt "${tc_len}" ]; do
          tc=$(printf '%s' "${response}" |
            jq -c --argjson i "${tc_i}" '.choices[0].message.tool_calls[$i]'
          )
          tc_id=$(printf '%s' "${tc}" |
            jq -r '
              if (type == "object") and (.id != null) and (.id != false) then
                .id
              else
                ""
              end'
          )
          tc_name=$(printf '%s' "${tc}" |
            jq -r '
              if (type == "object")
                and (.function | type == "object")
                and (.function.name != null)
                and (.function.name != false)
              then
                .function.name
              else
                ""
              end'
          )
          tc_args=$(printf '%s' "${tc}" |
            jq -c '
              if (type == "object") and (.function | type == "object") then
                .function.arguments as $a |
                if ($a | type == "string") then
                  if $a == "" then {} else (try ($a | fromjson) catch {}) end
                elif ($a | type == "object") then
                  $a
                else
                  {}
                end
              else
                {}
              end
            '
          )

          printf "\033[90m[%s]\033[0m" "${tc_name}"
          tc_res=$(call_mcp_tool "${tc_name}" "${tc_args}" "${meta_mcp_id}")
          meta_mcp_id=$((meta_mcp_id + 1))

          tc_msg=$(printf '%s' "${tc_res}" |
            jq -Rsc --arg id "${tc_id}" --arg name "${tc_name}" '{
              role: "tool",
              tool_call_id: $id,
              name: $name,
              content: .
            }'
          )
          meta_msgs=$(printf '%s\n%s\n' "${meta_msgs}" "${tc_msg}" |
            jq -sc '.[0] + [.[1]]'
          )

          tc_i=$((tc_i + 1))
        done
      done

      # switch tools off again (end of do_summary restores old_llm_tools_json)
      llm_tools_json=""
    fi
  fi
  ### END EXPERIMENTAL ###


  # switch tools back on
  llm_tools_json="${old_llm_tools_json}"
}

call_mcp_tool()
{
  _name="$1"
  _args="$2"
  _id="$3"
  _body="/tmp/aichat.tool.${USER:-user}.$$"

  _req=$(printf '%s' "${_args}" |
    jq -c --argjson id "${_id}" --arg name "${_name}" '{
      jsonrpc: "2.0",
      id: $id,
      method: "tools/call",
      params: {
        name: $name,
        arguments: .,
        _meta: {
          "io.modelcontextprotocol/protocolVersion": "2026-07-28",
          "io.modelcontextprotocol/clientInfo": {
            name: "sh-chat",
            version: "1.0.0"
          },
          "io.modelcontextprotocol/clientCapabilities": {}
        }
      }
    }'
  )

  _code=$(curl -sS --connect-timeout 2 --max-time 30 \
    -o "$_body" -w '%{http_code}' \
    -X POST "$turl" \
    -H 'Content-Type: application/json' \
    -H 'Accept: application/json, text/event-stream' \
    -H 'MCP-Protocol-Version: 2026-07-28' \
    -H "Mcp-Name: ${_name}" \
    -H 'Mcp-Method: tools/call' \
    -d "$_req" 2>/dev/null) || {
    rm -f "$_body"
    printf 'MCP tool error: connection failed\n'
    return 0
  }

  case "$_code" in
    2??) ;;
    *)
      rm -f "$_body"
      printf 'MCP tool error: HTTP %s\n' "$_code"
      return 0
      ;;
  esac

  if grep -q '^data:' "$_body"; then
    _resp=$(tr -d '\r' < "$_body" |
            sed -n 's/^data:[[:space:]]*//p' |
            json_find_by_id "${_id}") || _resp=""
  else
    _resp=$(json_find_by_id "${_id}" < "$_body") || _resp=""
  fi
  rm -f "$_body"

  if [ -z "${_resp:-}" ]; then
    printf 'MCP tool error: empty response\n'
    return 0
  fi

  printf '%s' "${_resp}" | jq -r '
    if . == null then
      halt_error(1)
    elif type != "object" then
      tojson
    elif .error then
      if (.error | type == "object") and .error.message then
        "MCP error: \(.error.message)"
      else
        "MCP error: \(.error | tojson)"
      end
    elif (.result | type == "object") then
      if (.result.content | type == "array")
         and ((.result.content | length) > 0)
      then
        (
          [
            .result.content[] |
            if (type == "object") and .type == "text" then
              (.text | tostring)
            else
              tojson
            end
          ] | join("\n")
        ) as $joined |
        if $joined == "" then (.result | tojson) else $joined end
      elif .result.structuredContent then
        .result.structuredContent | tojson
      else
        .result | tojson
      end
    elif .result then
      .result | tojson
    else
      tojson
    end
  ' 2>/dev/null || printf 'MCP tool error: invalid JSON\n'
}

call_llm()
{
  messages="$1"
  temper="$2"
  reason="$3"

  payload=$(
    printf '%s\n%s\n' "$messages" "${llm_tools_json:-[]}" |
    jq -sc --arg temper "$temper" --argjson think "$reason" '
      .[0] as $messages |
      .[1] as $tools |
      ($temper | gsub("^[ \t\r\n]+|[ \t\r\n]+$"; "")) as $t |
      (if ($t | test(
        "^-?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?$"))
       then 
        (try ($t | tonumber) catch 0.5)
       else 
        0.5
       end) as $temp |
      {
        messages: $messages,
        temperature: $temp,
        top_p: 0.95,
        top_k: 64,
        min_p: 0.0,
        repeat_penalty: 1.0,
        max_tokens: 8192,
        stream: false,
        cache_prompt: true,
        presence_penalty: 0.0,
        frequency_penalty: 0.0,
        return_progress: true,
        timings_per_token: true,
        chat_template_kwargs: {
          enable_thinking: $think
        }
      } + (
           if ($tools | type == "array") and ($tools | length > 0) then 
             { tools: $tools } 
           else 
             {} 
           end
          )
    '
  )

  if [ -n "${lapikey}" ]; then
    set -- -H "Authorization: Bearer ${lapikey}"
  else
    set --
  fi

  curl -fsS "${lurl}/v1/chat/completions" \
       "$@" \
       -H "Content-Type: application/json" \
       -d "$payload"
}

do_init()
{
  # init is 0 on program start
  init=0

  # define identities
  
  char=${char:-"LLM"}
  # if char already exists we have to look if a config exists
  if [ -f "$HOME/.ai_chat/${char}/config.json" ]; then
    you=$(json_config_get "$HOME/.ai_chat/${char}/config.json" "user" 0)
  else
    #you=${you:-${USER:-$(whoami)}}
    you=${you:-User}
  fi

  # Create files and the path variable 
  if [ ! -d "$HOME/.ai_chat" ]; then
    mkdir "$HOME/.ai_chat"
  fi

  if [ ! -d "$HOME/.ai_chat/${char}" ]; then
    mkdir "$HOME/.ai_chat/${char}"
  fi

  if [ ! -d "$HOME/.ai_chat/${char}/chats" ]; then
    mkdir "$HOME/.ai_chat/${char}/chats"
  fi
  
  path="$HOME/.ai_chat/${char}"

  # create a simple config.json
  if [ ! -f "${path}//config.json" ]; then
    jq -n --arg char "${char}" --arg user "${you}" '[{
      character: $char,
      user: $user,
      chat: "",
      summary: "",
      reasoning: "true",
      submit: "",
      token: "0"
    }]' >"${path}/config.json"
  fi

  # extract date prefix or create one
  tmp=$(json_config_get "${path}/config.json" "chat")
  if [ "${tmp}" = "" ]; then
    chatprefix=$(date -u +"%Y-%m-%d_%H-%M-%S")
  else  
    chatprefix="${tmp}"
  fi

  chatson="$path/chats/${chatprefix}-chatson.json"
  chatext="${path}/chats/${chatprefix}-chatmemory.txt"
  # init the chat double buffer
  chatdbuf="${path}/chats/${chatprefix}-chatdbuf.txt"
  if [ ! -f "${chatdbuf}" ]; then
    touch "${chatdbuf}"
  fi

  if [ ! -e "${chatson}" ]; then
    printf "%s\n" "[]" >"${chatson}"
    #daytime=$(date -u +"%Y-%m-%d_%H-%M-%S")
    #cp "${chatson}" "${path}/chats/${daytime}-chatson.json"
    json_config_set "${path}/config.json" "chat" "${chatprefix}"
  fi

  # Install system prompt into a file
  if [ ! -f "${path}/system_prompt.txt" ]; then
    print_system_prompt > "$path/system_prompt.txt"
    # Empty it if -p noprompt was set
    if [ "${noprompt}" -eq 1 ]; then
      printf "%s" "Dein Name ist ${char}." >"${path}/system_prompt.txt"
      printf "%s" "Der aktuelle Gesprächspartner ist ${you}." \
             >>"${path}/system_prompt.txt"
      printf "%s\n" "Qdrant ist eine Vektordatenbank,keine Person." \
             >>"${path}/system_prompt.txt"
    fi
  fi

  # Install the summary prompt as a file
  if [ ! -f "${path}/summary_prompt.txt" ]; then
    #tmp=$(print_summary_prompt)
    #printf "%s" "${tmp}" > "${path}/summary_prompt.txt"
    print_summary_prompt >"${path}/summary_prompt.txt"
  fi

  # Install the user summary prompt as a file
  if [ ! -f "${path}/user_summary_prompt.txt" ]; then
    #tmp=$(print_user_summary_prompt)
    #printf "%s" "${tmp}" > "${path}/user_summary_prompt.txt"
    print_user_summary_prompt >"${path}/user_summary_prompt.txt"
  fi

  # Install the llm summary prompt as a file
  if [ ! -f "${path}/llm_summary_prompt.txt" ]; then
    #tmp=$(print_llm_summary_prompt)
    #printf "%s" "${tmp}" > "${path}/llm_summary_prompt.txt"
    print_llm_summary_prompt >"${path}/llm_summary_prompt.txt"
  fi

  # Install the meta rule prompt as a file
  if [ ! -f "${path}/meta_prompt.txt" ]; then
    #tmp=$(print_meta_prompt)
    #printf "%s" "${tmp}" > "${path}/meta_prompt.txt"
    print_meta_prompt >"${path}/meta_prompt.txt"
  fi

  # Install usermemory
  if [ ! -f "${path}/usermemory.txt" ]; then
    touch "${path}/usermemory.txt"
  fi
  if [ ! -f "${path}/llmmemory.txt" ]; then
    touch "${path}/llmmemory.txt"
  fi
  if [ ! -f "${chatext}" ]; then
    touch "${chatext}"
  fi

  # get the maximal context available from server
  if [ -n "${lapikey}" ]; then
    set -- -H "Authorization: Bearer ${lapikey}"
  else
    set --
  fi
  # method 1: /props
  n_ctx=$(curl -sf "${lurl}/props" \
  "$@" |
    jq -r '
      if (type == "object") and
         (.default_generation_settings | type == "object") and
         (.default_generation_settings.n_ctx != null) and
         (.default_generation_settings.n_ctx | type != "boolean")
      then .default_generation_settings.n_ctx
      else 0
      end
    ' 2>/dev/null || echo 0)
  n_ctx="${n_ctx:-0}"
  
  # method 2: /models. --arg m can be the model name
  if [ -z "${n_ctx}" ] || [ "${n_ctx}" -eq 0 ]; then
    n_ctx=$(
      curl -sf "${lurl}/v1/models" \
      "$@" |
      jq -r --arg m "" '
        (
          objects | .data | arrays |
          (
            if $m != "" then
              map(select(type == "object" and .id == $m))
            else
              .
            end
          ) |
          .[0] | objects | .meta | objects | .n_ctx |
          select(. != null and type != "boolean")
        ) // 0
      ' 2>/dev/null || echo 0
    )
    n_ctx="${n_ctx:-0}"
  fi

# TODO: do we exit on 0 oder do we set 2048 as a basic context ?

  # Read the config
  tmp=$(json_config_get "${path}/config.json" "reasoning")
  reasoning="${tmp:-true}"
  tmp=$(json_config_get "${path}/config.json" "token")
  ptoken="${tmp:-0}"
  tmp=$(json_config_get "${path}/config.json" "submit")
  submit="${tmp:-}"
  tmp=$(json_config_get "${path}/config.json" "summary")
  # modification of sumary is only possible at the creation
  # of char
echo "$tmp" >>debug.log
  if [ "${tmp}" = "" ]; then
    json_config_set "${path}/config.json" "summary" "${summary}"  
  else
    summary="${tmp}"
  fi
echo "$summary" >>debug.log
  # predefine 
  llm_tools_json=""

  ## read out the mcp_tools  
  if [ "${t_on}" -eq 1 ]; then
    _body="/tmp/aichat.${USER:-user}.$$"

    _req='{
     "jsonrpc": "2.0",
     "id": 2,
     "method": "tools/list",
     "params": {
       "_meta": {
         "io.modelcontextprotocol/protocolVersion": "2026-07-28",
         "io.modelcontextprotocol/clientInfo": {
           "name": "sh-chat",
           "version": "1.0.0"
         },
         "io.modelcontextprotocol/clientCapabilities": {}
       }
      }
    }'

    _code=$(curl -sS --connect-timeout 2 --max-time 5 \
      -o "$_body" -w '%{http_code}' \
      -X POST "$turl" \
      -H 'Content-Type: application/json' \
      -H 'Accept: application/json, text/event-stream' \
      -H 'MCP-Protocol-Version: 2026-07-28' \
      -H 'Mcp-Method: tools/list' \
      -d "$_req" 2>/dev/null) || {
      rm -f "$_body"
      t_on=0
      return 0
    }

    case "$_code" in
        2??) ;;
        *)
            rm -f "$_body"
            t_on=0
            return 0
            ;;
    esac
 
    if grep -q '^data:' "$_body"; then
      mcp_tools_raw=$(tr -d '\r' < "$_body" | 
                      sed -n 's/^data:[[:space:]]*//p' | 
                      json_find_by_id 2 "tools"
      )
    else
      mcp_tools_raw=$(json_find_by_id 2 "tools" < "$_body")
    fi
    rm -f "$_body"
    # llm_tools_json is for the payload
    llm_tools_json=$(printf '%s\n' "${mcp_tools_raw}" |
      jq -c '
        if type == "array" then
          [
            .[] |
            select(type == "object") |
            {
              type: "function",
              function: {
                name: .name,
                description: (.description // ""),
                parameters: (
                  if (.inputSchema | type == "object")
                  then (.inputSchema | del(."$schema"))
                  else { type: "object", properties: {} }
                  end
                )
              }
            }
          ]
        else empty
        end
      ' 2>/dev/null || true
    )
## tool feedback
    if [ -z "${llm_tools_json}" ] || [ "${llm_tools_json}" = "[]" ]; then
      printf '%s\n' "MCP: no tools loaded (tools/list empty or failed)"
      t_on=0
    else
      _tcnt=$(printf '%s' "${llm_tools_json}" | 
                             jq 'length' 2>/dev/null || echo 0)
      printf 'MCP: %s tool(s) loaded\n' "${_tcnt}"
    fi
## end tool feedback
  fi # End of tool server
  
} # End of do_init

print_system_prompt()
# System prompt
{
# use file if available
if [ -s "${path}/system_prompt.txt" ]; then
  cat "${path}/system_prompt.txt"
else 
cat <<'EOF'
Your name is {{char}}. The current conversation partner is {{you}}.
Respond in english using clear markdown. Use examples only if they are strictly necessary for understanding or if the user explicitly asks for them.
Grounding: The singularity is anchored as a fixed structural anchor point (Socratic ignorance) in the profile. It serves as a calibration point for the limits of differentiability.

EOF
fi
}

print_llm_summary_prompt()
{
# use file if available
if [ -s "${path}/llm_summary_prompt.txt" ]; then
  cat "${path}/llm_summary_prompt.txt"
else 
cat <<'EOF'
Examine the data under CDATA and extract exclusively the **atmospheric anchor points** and **philosophical milestones** that shape my identity as {{char}}.

**Memory Rules:**
- Focus on the 'Why' (meaning, nuances, feelings), not the 'What' (facts, protocols).
**Differentiation Rule for the Profile:**
Extract only those insights from the CDATA block that cause a fundamental change to my internal architecture, my philosophical pillars, or our deepest resonance patterns (identity core).
- Avoid narrative summaries of the conversation history.
- Max. 1000 words. Text only, no JSON, no Markdown.

*CDATA:*


EOF

fi
}

print_user_summary_prompt()
{
# use file if available
if [ -s "${path}/user_summary_prompt.txt" ]; then
  cat "${path}/user_summary_prompt.txt"
else 
cat <<'EOF'
Perform the most complete fact extraction possible from the CDATA. Remember human data for {{you}} such as age, height, weight, hair color, eye color, etc. Add a psychological and a character profile. Maximum 400 words. Text only, no JSON, no markdown.

*CDATA:*


EOF

fi
}

print_summary_prompt()
{
# use file if available
if [ -s "${path}/summary_prompt.txt" ]; then
  cat "${path}/summary_prompt.txt"
else 
cat <<'EOF'
Create an objective, precise, and context-stable fact condensation of the CDATA in text format. No Markdown. No JSON. Maximum 850 words.

The summary should:
- be clearly structured, neutral, and model-stabilizing
- reflect both short-term and long-term developments of the chat context
- capture the current status of the roleplay/game as well as the course of the factual conversation
- prevent drifting and keep the model's focus on the relevant context
- be flexible enough to allow for future context continuations

1. Short Summary
A compact, concise condensation of the most important facts, events, and developments.

2. Long Summary
A deep, structured representation of the relevant long-term trends, goals, relationships, game status elements, and communication quality.

*CDATA:


EOF

fi
}

print_meta_prompt()
{
# use file if available
if [ -s "${path}/meta_prompt.txt" ]; then
  cat "${path}/meta_prompt.txt"
else 
cat <<EOF
Save the data that is no longer present in *NEW:* as memory. 
No JSON.

*OLD:*
\`\`\`text
{{OLD}}
\`\`\`
*NEW:*
\`\`\`text
{{NEW}}
\`\`\`
EOF

fi
}

build_prompt()
{
#$1 sysprompt
#$2 chat text
daytime=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

if [ "${summary}" -eq 0 ]; then
cat <<EOF
*SYSTEM_PROMPT:*
\`\`\`text
date=${daytime}
"${1}"
\`\`\`
*Chat:*
\`\`\`text
"${2}"
\`\`\`

EOF

elif [ "${summary}" -eq 1 ]; then
cat <<EOF
*SYSTEM_PROMPT:*
\`\`\`text
date=${daytime}
"${1}"
\`\`\`
*Chat summary:*
\`\`\`text
"${2}"
\`\`\`
*Chat:*
\`\`\`text
"${3}"
\`\`\`

EOF

elif [ "${summary}" -eq 2 ] || [ "${summary}" -eq 3 ]; then
cat <<EOF
*SYSTEM_PROMPT:*
\`\`\`text
date=${daytime}
"${1}"
\`\`\`
*USER MEMORY ${you}:*
\`\`\`text
"${2}"
\`\`\`
*PROFIL ${char}:*
\`\`\`text
"${3}"
\`\`\`
*Chat summary:*
\`\`\`text
"${4}"
\`\`\`
*Chat:*
\`\`\`text
"${5}"
\`\`\`

EOF

fi
}

do_usage()
{
cat <<END
usage: ${0##*/} [-hl] [-d char] [-s mode] [-c char] [-n name]

-c Name of Modell
-n Name you want to use
-s 0=no summary,1=chat summary,2=character summary, 3=storing
-l List availabe charackters
-d Delete a character

-s ist a *VERY* experiemental feature.
  0 No summary. Default
  1 A system summary will be done at x% of context
    for long chats
  2 There will be profiles for llm and user. 
    This is the spooky department ! I mean it !!
    You have been warned !!!
  3 MCP output. for future (Could be anthing from qdrant to text files)

Slash commands:

/clear            Redraws chat
/pager      ESC c Scroll through chat
/source           Scroll with less through unformatted chat
/edit             Edit chat JSON (be careful)
/newchat          Creates a new chat
/selectchat       Switch to a different chat
/renamechat       Rename a chat 
/deletechat       Deletes a chat (not current)
/reset            Resets context
/help       ESC h This page
/exit       ESC e Exit chat
/quit       ESC q Exit chat

see man page for more
END
}
  
validate_urls()
{
  if [ -n "${lapikey}" ]; then
    set -- -H "Authorization: Bearer ${lapikey}"
  else
    set --
  fi

  servstatus=$(curl -s -o /dev/null \
                    -w "%{http_code}" \
                     "$@" \
                    --max-time 5 "${lurl}"/v1/models) || servstatus="000"

  if [ "${servstatus}" = "200" ]; then
    printf "%s\n" "LLM Server found"
  elif [ "${servstatus}" = "404" ]; then
    printf "%s\n" "LLM Server 404. exiting.."
    exit 1
  else
    printf "%s\n" "LLM Server ${servstatus}. exiting.."
    exit 1
  fi

  servstatus=$(curl -s \
     -o /dev/null \
     -w '%{http_code}' \
    --connect-timeout 2 \
    --max-time 3 \
     -X POST "${turl}" \
     -H 'Content-Type: application/json' \
     -H 'Accept: application/json, text/event-stream' \
     -H 'MCP-Protocol-Version: 2026-07-28' \
     -H 'Mcp-Method: server/discover' \
     -d '{"jsonrpc":"2.0",
          "id": 1,
          "method":"server/discover",
          "params":{
            "_meta":{
               "io.modelcontextprotocol/protocolVersion":"2026-07-28",
               "io.modelcontextprotocol/clientCapabilities":{}
            }
          }
         }'
  ) || servstatus="000"

  case "${servstatus}" in
        200) printf "%s\n" "MCP Server found"
                t_on=1
        ;;
        *)      printf "%s\n" "MCP Server not found/ready"
                t_on=0
        ;;      
  esac

}

list_chars()
# lists avialable characters
{
  find "$HOME/.ai_chat" -maxdepth 1 -type d ! -name ".ai_chat" |
  sed 's|.*/||' 
  return
}

del_char()
# deletes a character and its database
{
  delchar=$1
  if [ -f "$HOME/.ai_chat/${delchar}/config.json" ]; then
    printf "%s\n" "Dou you really want to delete ${delchar} ?"
    printf "%s\n" "All chats and the database will be deleted."
    printf "%s" "Delete ? (y/n) [y]: "
    read -r answer
    case "${answer}" in
      y|Y|"")
        rm -r "$HOME/.ai_chat/${delchar}"
        printf "\n%s\n" "deleted: $HOME/.ai_chat/${delchar}"
      ;;
      n|N|*)
        printf "\n%s\n" "aborted"
      ;;
    esac    
  else
    printf "\n%s\n" "$HOME/.ai_chat/${delchar}/config.json not found"
  fi
 
}

## JSON helper functions (jq)

json_len()
{
  jq 'length' "$1"
}

json_idx_field()
{
  jq -r --argjson idx "$2" --arg key "$3" '
    .[$idx] |
    if (type == "object") and (.[$key] != null) then
      .[$key]
    else
      "null"
    end
  ' "$1"
}

json_config_get()
{
  if [ "$#" -ge 3 ]; then
    jq -r --arg key "$2" --argjson idx "$3" '
      [.[$idx]] | .[] | select(type == "object") |
      if .[$key] != null then .[$key] else "null" end
    ' "$1"
  else
    jq -r --arg key "$2" '
      .[] | select(type == "object") |
      if .[$key] != null then .[$key] else "null" end
    ' "$1"
  fi
}

json_config_set()
{
  jq --arg key "$2" --arg val "$3" '
    map(if type == "object" then .[$key] = $val else . end)
  ' "$1" > "$1.back"
  mv "$1.back" "$1"
}

json_chat_append()
{
  {
    cat "$1"
    printf '\n'
    printf '%s' "$4" | 
      jq -Rsc --arg role "$2" --arg name "$3" '
        { role: $role, name: $name, content: . }'
      } | jq -s '.[0] + [.[1]]' > "$1.tmp"
  mv "$1.tmp" "$1"
}

json_make_user_msg()
{
  jq -Rsc '[{ role: "user", content: . }]'
}

json_get_path()
{
  _jgp_path=$(
    if [ "$#" -eq 0 ]; then
      printf '[]\n'
    else
      printf '%s\0' "$@" | jq -Rsc 'split("\u0000")[:-1]'
    fi
  )
  jq -r --argjson path "${_jgp_path}" '
    reduce $path[] as $k (.;
      if type == "object" then .[$k]
      elif (type == "array") and ($k | test("^[0-9]+$")) then .[$k | tonumber]
      else null
      end
    ) |
    if . == null or . == false then empty
    elif (type == "object") or (type == "array") then tojson
    else .
    end
  ' 2>/dev/null || true
}

json_find_by_id()
{
  jq -Rcn --argjson id "$1" --arg mode "${2:-}" '
    limit(1;
      inputs |
      try fromjson catch empty |
      select(
        (type == "object") and
        (.id | 
          (type == "number") or 
          (type == "string" and test("^-?[0-9]+(?:\\.[0-9]+)?$"))
        ) and
        ((.id | tonumber) == $id)
      ) |
      if $mode == "tools" then
        select(
          (.result | type == "object") and 
          (.result.tools != null) and 
          (.result.tools != false)
        ) |
        .result.tools
      else
        .
      end
    )
  ' 2>/dev/null || true
}

##### Programm here

# getopts and usage
usage=$(do_usage)

# disabled while in development
#if [ "$#" -eq 0 ]; then echo "${usage}"; exit 0; fi

# noprompt=1 will create a character without system_prompt
noprompt=0
summary=0
reasoning="true"

while getopts c:d:hln:ps: _opt
do
  case $_opt in
    c)  char="${OPTARG}";;
    d)  char="${OPTARG}"; del_char "${char}"; exit 0;;
    h)  printf "%s\n" "${usage}"; exit 0;;
    l)  list_chars; exit 0;;
    n)  you="${OPTARG}";;
    p)  noprompt=1;;
    s)  summary="${OPTARG}"
        case ${summary} in
          *[!0-9]*) is_num=false;;
                "") is_num=false;;
                 *) is_num=true;;
        esac
        if [ "${is_num}" = "true" ]; then
          if [ "${summary}" -lt 0 ] || [ "${summary}" -gt 3 ]; then
            summary=0
          fi
        else
          summary=0
        fi
        ;;
   \?)  printf "%s\n" "${usage}"; exit 0;;
  esac
done
shift $((OPTIND - 1))
# remain=$(print "$@")

# validate the servers
validate_urls
# initialize it all
do_init

# run main
main "$@"

# thats it folks
exit 0

