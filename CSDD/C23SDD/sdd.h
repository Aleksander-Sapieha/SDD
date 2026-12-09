/*
**  File: SDD/CSDD/C23SDD/sdd.h
**
**  Creator: Aleksander Sapieha (sourceguy68@gmail.com)
**
**  Contributors:
**  Aleksander Sapieha (sourceguy68@gmail.com)
*/

#ifdef __cplusplus
extern "C" {
#endif // __cplusplus

#ifndef _SDD_H
#define _SDD_H


#include "sdd_parser.h"

int sdd_loads(
    const char* source,
    SDDDocument* document,
    SDDError* error
);

int sdd_load(
    const char* filepath,
    SDDDocument* document,
    SDDError* error
);

int sdd_dumps(
    const Value* data,
    char** output,
    SDDError* error
);

int sdd_dump(
    const Value* data,
    const char* filepath,
    SDDError* error
);

static void serializer_error(
    SDDError* error,
    SDDErrorType type,
    const char* message
) {
    if (!error)
        return;

    error->type = type;

    snprintf(
        error->message,
        sizeof(error->message),
        "%s",
        message
    );
}

static int serialize_value(
    StringBuilder* sb,
    const Value* value,
    int indent
);

static int serialize_assignment(
    StringBuilder* sb,
    const char* name,
    const Value* value,
    int indent
);


typedef struct {
    char* data;
    size_t length;
    size_t capacity;
} StringBuilder;

#endif // _SDD_H

#ifdef __cplusplus
}
#endif // __cplusplus

